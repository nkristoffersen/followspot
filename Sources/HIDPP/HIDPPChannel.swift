import Foundation
import IOKit
import IOKit.hid

/// A HID++ transport over one IOHIDDevice interface (the vendor-defined HID++ collection
/// of a receiver, or of a directly connected device).
///
/// IOHID callbacks run on a private thread with its own run loop, so `request` may be called
/// (blocking) from any other thread. Do not call `request` from inside `notificationHandler`.
public final class HIDPPChannel: @unchecked Sendable {
    public let device: IOHIDDevice
    public let productID: Int
    public let productName: String
    public let transport: String

    /// Called on the channel's IO thread for every HID++ report that is not a pending reply.
    public var notificationHandler: ((HIDPPMessage) -> Void)?
    /// Called once if the device is removed.
    public var removalHandler: (() -> Void)?

    private let lock = NSLock()
    private var pending: (request: HIDPPMessage, semaphore: DispatchSemaphore, reply: HIDPPMessage?)?
    private let requestLock = NSLock()
    private var reportBuffer: UnsafeMutablePointer<UInt8>
    private let reportBufferSize = 64
    private var ioThread: Thread?
    private var ioRunLoop: CFRunLoop?
    private var isOpen = false
    private var nextSoftwareID: UInt8 = 0x1

    public var debugLogging = false

    public init(device: IOHIDDevice) {
        self.device = device
        productID = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int) ?? 0
        productName = (IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String) ?? "Unknown"
        transport = (IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String) ?? "?"
        reportBuffer = .allocate(capacity: reportBufferSize)
    }

    deinit {
        close()
        reportBuffer.deallocate()
    }

    /// Whether this channel is a receiver (Bolt / Unifying) rather than a direct connection.
    public var isReceiver: Bool { transport == "USB" && productName.localizedCaseInsensitiveContains("receiver") }

    public func open() throws {
        guard !isOpen else { return }
        let result = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard result == kIOReturnSuccess else { throw HIDPPError.sendFailed(result) }
        isOpen = true

        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            guard let self else { return }
            self.ioRunLoop = CFRunLoopGetCurrent()
            let ctx = Unmanaged.passUnretained(self).toOpaque()
            IOHIDDeviceRegisterInputReportCallback(
                self.device, self.reportBuffer, self.reportBufferSize,
                { context, _, _, _, reportID, report, length in
                    guard let context else { return }
                    let channel = Unmanaged<HIDPPChannel>.fromOpaque(context).takeUnretainedValue()
                    var bytes = Array(UnsafeBufferPointer(start: report, count: length))
                    // Some stacks strip the report ID from the buffer; restore it.
                    if bytes.first != UInt8(truncatingIfNeeded: reportID) {
                        bytes.insert(UInt8(truncatingIfNeeded: reportID), at: 0)
                    }
                    channel.handleInput(bytes)
                }, ctx)
            IOHIDDeviceRegisterRemovalCallback(
                self.device,
                { context, _, _ in
                    guard let context else { return }
                    let channel = Unmanaged<HIDPPChannel>.fromOpaque(context).takeUnretainedValue()
                    channel.removalHandler?()
                }, ctx)
            IOHIDDeviceScheduleWithRunLoop(self.device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
            ready.signal()
            while !Thread.current.isCancelled {
                CFRunLoopRunInMode(.defaultMode, 1.0, false)
            }
            IOHIDDeviceUnscheduleFromRunLoop(self.device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        }
        thread.name = "HIDPPChannel.io"
        thread.qualityOfService = .userInteractive
        ioThread = thread
        thread.start()
        ready.wait()
    }

    public func close() {
        guard isOpen else { return }
        ioThread?.cancel()
        if let rl = ioRunLoop { CFRunLoopStop(rl) }
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        isOpen = false
    }

    /// Sends a message without waiting for a reply.
    public func send(_ message: HIDPPMessage) throws {
        let bytes = message.bytes
        if debugLogging { print("  -> \(bytes.hex)") }
        let result = bytes.withUnsafeBufferPointer { buf in
            IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(bytes[0]), buf.baseAddress!, buf.count)
        }
        guard result == kIOReturnSuccess else { throw HIDPPError.sendFailed(result) }
    }

    /// Sends a request and blocks until the matching reply (or error) arrives.
    @discardableResult
    public func request(
        _ message: HIDPPMessage, timeout: TimeInterval = 1.0,
        assignSoftwareID: Bool = true
    ) throws -> HIDPPMessage {
        requestLock.lock()
        defer { requestLock.unlock() }

        var message = message
        lock.lock()
        if assignSoftwareID {
            message.softwareID = nextSoftwareID
            nextSoftwareID = nextSoftwareID == 0xF ? 0x1 : nextSoftwareID + 1
        }
        let semaphore = DispatchSemaphore(value: 0)
        pending = (message, semaphore, nil)
        lock.unlock()

        do {
            try send(message)
        } catch {
            lock.lock()
            pending = nil
            lock.unlock()
            throw error
        }

        let waited = semaphore.wait(timeout: .now() + timeout)
        lock.lock()
        let reply = pending?.reply
        pending = nil
        lock.unlock()

        guard waited == .success, let reply else { throw HIDPPError.timeout }
        if let code = reply.errorCode {
            throw HIDPPError.protocolError(code: code, hidpp20: reply.isError20)
        }
        return reply
    }

    private func handleInput(_ bytes: [UInt8]) {
        guard let message = HIDPPMessage(bytes: bytes) else { return }
        if debugLogging { print("  <- \(bytes.hex)") }
        lock.lock()
        if let p = pending, p.reply == nil, p.request.isAnswered(by: message) {
            pending?.reply = message
            lock.unlock()
            p.semaphore.signal()
            return
        }
        lock.unlock()
        notificationHandler?(message)
    }
}

// MARK: - Discovery

public enum HIDPPDiscovery {
    public static let logitechVendorID = 0x046D

    /// Matching dictionaries for Logitech HID++ collections:
    /// 0xFF00/0x0001 (USB receivers, wired) and 0xFF43/0x0202 (Bluetooth LE devices).
    public static var matching: [[String: Any]] {
        [
            [kIOHIDVendorIDKey: logitechVendorID, kIOHIDPrimaryUsagePageKey: 0xFF00, kIOHIDPrimaryUsageKey: 0x0001],
            [kIOHIDVendorIDKey: logitechVendorID, kIOHIDPrimaryUsagePageKey: 0xFF43, kIOHIDPrimaryUsageKey: 0x0202],
        ]
    }

    /// One-shot enumeration of currently attached HID++ interfaces.
    public static func currentDevices() -> [IOHIDDevice] {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatchingMultiple(manager, matching as CFArray)
        guard let set = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return [] }
        return Array(set)
    }
}
