import Foundation
import IOKit.hid

/// Applies key remaps to the F75 only, using macOS's built-in hidutil.
/// No permissions are needed. macOS drops these mappings when the keyboard
/// reconnects, so the app re-applies them whenever the keyboard appears.
final class MacRemapper {
    private static let keyboardPage: UInt64 = 0x7_0000_0000
    private static let consumerPage: UInt64 = 0xC_0000_0000

    /// Wired cable, 2.4 GHz receiver and Bluetooth. hidutil mappings work on all three,
    /// so remaps and F75-key actions follow the keyboard whichever way it connects.
    private static let devices: [(vendor: Int, product: Int)] = [
        (F75.wiredVendorID, F75.wiredProductID),
        (F75.receiverVendorID, F75.receiverProductID),
        (F75.bluetoothVendorID, F75.bluetoothProductID),
    ]

    private let watcher: IOHIDManager
    private var current: [(src: UInt64, dst: UInt64)] = []
    private var pending: DispatchWorkItem?

    init() {
        watcher = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matches: [[String: Any]] = Self.devices.map {
            [kIOHIDVendorIDKey: $0.vendor, kIOHIDProductIDKey: $0.product]
        }
        IOHIDManagerSetDeviceMatchingMultiple(watcher, matches as CFArray)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(watcher, { ctx, _, _, _ in
            guard let ctx else { return }
            Unmanaged<MacRemapper>.fromOpaque(ctx).takeUnretainedValue().scheduleReapply()
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(watcher, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
    }

    /// remaps: physical key to target. triggers: physical keys sent as F13 to F20 so the
    /// action engine can tell them apart from other keyboards.
    func apply(remaps: [MacRemap], triggers: [(usage: UInt16, slotUsage: UInt16)]) {
        var pairs: [(src: UInt64, dst: UInt64)] = []
        let triggerSources = Set(triggers.map { $0.usage })
        for r in remaps where !triggerSources.contains(r.fromUsage) {
            let dst = (r.toMedia ? Self.consumerPage : Self.keyboardPage) | UInt64(r.toUsage)
            pairs.append((Self.keyboardPage | UInt64(r.fromUsage), dst))
        }
        for t in triggers {
            pairs.append((Self.keyboardPage | UInt64(t.usage), Self.keyboardPage | UInt64(t.slotUsage)))
        }
        current = pairs
        push()
    }

    func clear(wait: Bool = false) {
        current = []
        push(wait: wait)
    }

    private func scheduleReapply() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.push() }
        pending = work
        // Give macOS a moment to finish setting up the device.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
    }

    private func push(wait: Bool = false) {
        let entries = current.map {
            "{\"HIDKeyboardModifierMappingSrc\":\($0.src),\"HIDKeyboardModifierMappingDst\":\($0.dst)}"
        }.joined(separator: ",")
        let mapping = "{\"UserKeyMapping\":[\(entries)]}"
        for d in Self.devices {
            let matching = "{\"VendorID\":\(d.vendor),\"ProductID\":\(d.product)}"
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/hidutil")
            p.arguments = ["property", "--matching", matching, "--set", mapping]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            do {
                try p.run()
                if wait { p.waitUntilExit() }
            } catch {
                NSLog("F75 Studio: hidutil failed: \(error.localizedDescription)")
            }
        }
    }
}
