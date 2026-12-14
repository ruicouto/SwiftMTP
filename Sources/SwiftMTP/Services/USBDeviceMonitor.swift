import Foundation
import IOKit
import IOKit.usb

final class USBDeviceMonitor {
    private var notificationPort: IONotificationPortRef?
    private var addedIterator: io_iterator_t = 0
    private var removedIterator: io_iterator_t = 0
    private var isStarted = false

    var onDeviceAttached: (() -> Void)?
    var onDeviceDetached: (() -> Void)?

    func start() {
        guard !isStarted else { return }
        isStarted = true

        let port = IONotificationPortCreate(kIOMainPortDefault)
        guard let port else { return }
        notificationPort = port
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        if let matchAdded = IOServiceMatching(kIOUSBDeviceClassName) {
            IOServiceAddMatchingNotification(
                port,
                kIOFirstMatchNotification,
                matchAdded,
                { refcon, iterator in
                    USBDeviceMonitor.drainIterator(iterator, suppressCallback: false) {
                        guard let refcon else { return }
                        let monitor = Unmanaged<USBDeviceMonitor>.fromOpaque(refcon).takeUnretainedValue()
                        monitor.onDeviceAttached?()
                    }
                },
                selfPtr,
                &addedIterator
            )
            USBDeviceMonitor.drainIterator(addedIterator, suppressCallback: true) {}
        }

        if let matchRemoved = IOServiceMatching(kIOUSBDeviceClassName) {
            IOServiceAddMatchingNotification(
                port,
                kIOTerminatedNotification,
                matchRemoved,
                { refcon, iterator in
                    USBDeviceMonitor.drainIterator(iterator, suppressCallback: false) {
                        guard let refcon else { return }
                        let monitor = Unmanaged<USBDeviceMonitor>.fromOpaque(refcon).takeUnretainedValue()
                        monitor.onDeviceDetached?()
                    }
                },
                selfPtr,
                &removedIterator
            )
            USBDeviceMonitor.drainIterator(removedIterator, suppressCallback: true) {}
        }
    }

    func stop() {
        if addedIterator != 0 {
            IOObjectRelease(addedIterator)
            addedIterator = 0
        }
        if removedIterator != 0 {
            IOObjectRelease(removedIterator)
            removedIterator = 0
        }
        if let port = notificationPort {
            IONotificationPortDestroy(port)
            notificationPort = nil
        }
        isStarted = false
    }

    deinit {
        stop()
    }

    private static func drainIterator(_ iterator: io_iterator_t, suppressCallback: Bool, onMatch: () -> Void) {
        var found = false
        while case let service = IOIteratorNext(iterator), service != 0 {
            found = true
            IOObjectRelease(service)
        }
        if found && !suppressCallback {
            onMatch()
        }
    }
}
