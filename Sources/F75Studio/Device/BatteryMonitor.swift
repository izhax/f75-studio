import Foundation
import IOKit

/// Best effort battery reading. macOS publishes BatteryPercent for many Bluetooth HID devices.
/// Whether the F75 reports it over Bluetooth is not verified, so the UI hides this when nothing is found.
final class BatteryMonitor: ObservableObject {
    @Published private(set) var percent: Int?
    @Published private(set) var deviceName: String?
    private var timer: Timer?

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        var found: (Int, String)?
        for className in ["AppleDeviceManagementHIDEventService", "IOHIDDevice"] {
            var iterator: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(iterator) }
            var service = IOIteratorNext(iterator)
            while service != 0 {
                defer { IOObjectRelease(service); service = IOIteratorNext(iterator) }
                let product = property(service, "Product") as? String ?? ""
                let vendor = property(service, "VendorID") as? Int ?? 0
                let looksLikeF75 = product.uppercased().contains("AULA") || product.uppercased().contains("F75")
                    || vendor == F75.wiredVendorID || vendor == F75.receiverVendorID
                guard looksLikeF75, let level = property(service, "BatteryPercent") as? Int else { continue }
                found = (level, product.isEmpty ? "F75" : product)
            }
            if found != nil { break }
        }
        DispatchQueue.main.async {
            self.percent = found?.0
            self.deviceName = found?.1
        }
    }

    private func property(_ service: io_object_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }
}
