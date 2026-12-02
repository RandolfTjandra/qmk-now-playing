// Talks to the keyboard over QMK's Raw HID interface: 32-byte reports on usage page 0xFF60.
import Foundation
import IOKit.hid

final class Keyboard {
    static let vendorID = 0x4273   // boardsource
    static let productID = 0x7563  // unicorne
    static let usagePage = 0xFF60  // QMK Raw HID
    static let usage = 0x61
    static let reportSize = 32

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private(set) var device: IOHIDDevice?
    private var inBuf = [UInt8](repeating: 0, count: Keyboard.reportSize)
    private var replies: [[UInt8]] = []

    /// Called when the keyboard is plugged in (true) or unplugged (false).
    var onConnect: ((Bool) -> Void)?

    init() {
        let match: [String: Any] = [
            kIOHIDVendorIDKey: Keyboard.vendorID, kIOHIDProductIDKey: Keyboard.productID,
            kIOHIDPrimaryUsagePageKey: Keyboard.usagePage, kIOHIDPrimaryUsageKey: Keyboard.usage,
        ]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, dev in
            let me = Unmanaged<Keyboard>.fromOpaque(ctx!).takeUnretainedValue()
            me.attach(dev)
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, dev in
            let me = Unmanaged<Keyboard>.fromOpaque(ctx!).takeUnretainedValue()
            if me.device == dev { me.device = nil; me.onConnect?(false) }
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    /// Looks for the keyboard directly. macOS's plug-in notice can go missing when the keyboard
    /// drops and comes back several times in a row (as it does while flashing), so the helper
    /// calls this every few seconds while it has no keyboard.
    func rescan() {
        guard device == nil, let set = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>, let dev = set.first else { return }
        attach(dev)
    }

    /// Forget the keyboard (e.g. it stopped answering); the next rescan picks it up again.
    func drop() {
        guard device != nil else { return }
        device = nil
        onConnect?(false)
    }

    private func attach(_ dev: IOHIDDevice) {
        if device == dev { return }
        device = dev
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        inBuf.withUnsafeMutableBufferPointer { buf in
            IOHIDDeviceRegisterInputReportCallback(dev, buf.baseAddress!, buf.count, { ctx, _, _, _, _, report, len in
                let me = Unmanaged<Keyboard>.fromOpaque(ctx!).takeUnretainedValue()
                me.replies.append(Array(UnsafeBufferPointer(start: report, count: len)))
            }, ctx)
        }
        onConnect?(true)
    }

    /// Sends one message (padded to 32 bytes). Returns false if no keyboard or the send failed.
    @discardableResult
    func send(_ bytes: [UInt8]) -> Bool {
        guard let dev = device else { return false }
        var msg = bytes + [UInt8](repeating: 0, count: max(0, Keyboard.reportSize - bytes.count))
        msg = Array(msg.prefix(Keyboard.reportSize))
        return IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, 0, msg, msg.count) == kIOReturnSuccess
    }

    /// Runs the run loop until a reply arrives or `timeout` passes.
    func waitForReply(timeout: TimeInterval) -> [UInt8]? {
        let end = Date().addingTimeInterval(timeout)
        while replies.isEmpty && Date() < end {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
        return replies.isEmpty ? nil : replies.removeFirst()
    }

    /// Waits up to `timeout` for the keyboard to show up.
    func waitForDevice(timeout: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while device == nil && Date() < end {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
        }
        return device != nil
    }
}
