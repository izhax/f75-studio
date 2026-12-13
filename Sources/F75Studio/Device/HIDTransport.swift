import Foundation
import IOKit
import IOKit.hid

/// Finds the F75's wired vendor interface and exchanges 520-byte feature reports with it.
/// All report IO is synchronous; call it from a background queue, never the main thread.
final class HIDTransport {
    private let manager: IOHIDManager
    private var device: IOHIDDevice?
    private let lock = NSLock()

    /// Called on the main thread when the keyboard appears or disappears.
    var onConnectionChange: ((Bool) -> Void)?
    private(set) var openError: String?

    var isConnected: Bool {
        lock.lock(); defer { lock.unlock() }
        return device != nil
    }

    init() {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        // No usage-page filter: on real F75 units the config interface's primary usage is
        // Generic Desktop (0x01/0x80) and 0xFF00 only appears in its secondary usage pairs.
        // deviceAdded picks the right interface by its 520-byte feature report size.
        let matching: [String: Any] = [
            kIOHIDVendorIDKey: F75.wiredVendorID,
            kIOHIDProductIDKey: F75.wiredProductID,
        ]
        IOHIDManagerSetDeviceMatching(manager, matching as CFDictionary)

        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, dev in
            guard let ctx else { return }
            Unmanaged<HIDTransport>.fromOpaque(ctx).takeUnretainedValue().deviceAdded(dev)
        }, context)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, dev in
            guard let ctx else { return }
            Unmanaged<HIDTransport>.fromOpaque(ctx).takeUnretainedValue().deviceRemoved(dev)
        }, context)

        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        NSLog("F75Studio: HID manager open 0x%08X", result)
        if result == kIOReturnNotPermitted {
            openError = "macOS blocked access to the keyboard. Allow F75 Studio under System Settings, Privacy & Security, Input Monitoring."
        } else if result != kIOReturnSuccess {
            openError = String(format: "Could not open USB devices (0x%08X).", result)
        }
    }

    private func deviceAdded(_ dev: IOHIDDevice) {
        // The F75 exposes several vendor collections. Configuration uses the one with 520-byte feature reports.
        let size = IOHIDDeviceGetProperty(dev, kIOHIDMaxFeatureReportSizeKey as CFString) as? Int ?? 0
        guard size >= F75.reportSize - 1 else { return }
        lock.lock()
        device = dev
        lock.unlock()
        onConnectionChange?(true)
    }

    private func deviceRemoved(_ dev: IOHIDDevice) {
        lock.lock()
        let wasOurs = device.map { CFEqual($0, dev) } ?? false
        if wasOurs { device = nil }
        lock.unlock()
        if wasOurs { onConnectionChange?(false) }
    }

    private func currentDevice() throws -> IOHIDDevice {
        lock.lock(); defer { lock.unlock() }
        guard let device else { throw F75Error.notConnected }
        return device
    }

    // MARK: Raw reports

    func sendFeature(_ bytes: [UInt8]) throws {
        let dev = try currentDevice()
        precondition(bytes.count == F75.reportSize && bytes[0] == F75.reportID)
        let result = bytes.withUnsafeBufferPointer { buf in
            IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, CFIndex(F75.reportID), buf.baseAddress!, buf.count)
        }
        guard result == kIOReturnSuccess else {
            throw F75Error.io(String(format: "set report failed (0x%08X)", result))
        }
    }

    func receiveFeature() throws -> [UInt8] {
        let dev = try currentDevice()
        var buffer = [UInt8](repeating: 0, count: F75.reportSize)
        buffer[0] = F75.reportID
        var length = CFIndex(buffer.count)
        let result = buffer.withUnsafeMutableBufferPointer { buf in
            IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, CFIndex(F75.reportID), buf.baseAddress!, &length)
        }
        guard result == kIOReturnSuccess else {
            throw F75Error.io(String(format: "get report failed (0x%08X)", result))
        }
        var reply = Array(buffer.prefix(Int(length)))
        // macOS normally returns the report ID as byte 0. If a driver strips it, put it back
        // so the reply lines up with the documented header.
        if let first = reply.first, first != F75.reportID {
            reply.insert(F75.reportID, at: 0)
            if reply.count > F75.reportSize { reply.removeLast() }
        }
        return reply
    }

    // MARK: Protocol operations

    func readModelIdentity() throws -> [UInt8] {
        try sendFeature(Packet.identityRequest)
        usleep(F75.readDelay)
        return try Packet.decodeIdentity(receiveFeature())
    }

    func read(_ bank: Bank) throws -> [UInt8] {
        try sendFeature(bank.readRequest())
        usleep(F75.readDelay)
        return try bank.decode(receiveFeature())
    }

    func write(_ bank: Bank, payload: [UInt8]) throws {
        try sendFeature(bank.writePacket(payload))
        usleep(F75.writeDelay)
    }
}
