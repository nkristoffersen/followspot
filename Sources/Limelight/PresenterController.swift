import AppKit
import ApplicationServices
import HIDPP
import IOKit.hid

/// Finds the Spotlight presenter, diverts its top ("highlight") button with raw motion, and
/// turns those HID++ notifications into overlay show/hide and cursor movement.
///
/// Only the highlight button is diverted. Next/Back keep their native keyboard behaviour, so
/// slide navigation works even if this app is not running.
@MainActor
final class PresenterController {
    /// CID of the Spotlight / Spotlight 2 top button (verified on Spotlight 2 via hidpp-probe).
    nonisolated static let highlightCID: UInt16 = 0x00D8

    enum Status: Equatable {
        case searching
        case asleep(name: String)
        case connected(name: String)
        case error(String)

        var label: String {
            switch self {
            case .searching: return "No presenter found"
            case .asleep(let n): return "\(n): asleep (press a button)"
            case .connected(let n): return "\(n): connected"
            case .error(let e): return "Error: \(e)"
            }
        }
    }

    var onStatusChange: ((Status, BatteryInfo?) -> Void)?
    var onHighlight: ((Bool) -> Void)?

    private(set) var status: Status = .searching { didSet { publish() } }
    private(set) var battery: BatteryInfo? { didSet { publish() } }

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    private let queue = DispatchQueue(label: "limelight.presenter", qos: .userInteractive)
    private let settings = Settings.shared

    // Accessed on `queue` only.
    private nonisolated(unsafe) var channel: HIDPPChannel?
    private nonisolated(unsafe) var presenter: HIDPPDevice?
    private nonisolated(unsafe) var presenterName = "Spotlight"
    private nonisolated(unsafe) var diverted = false

    private var highlightHeld = false
    private var batteryTimer: Timer?

    func start() {
        IOHIDManagerSetDeviceMatchingMultiple(manager, HIDPPDiscovery.matching as CFArray)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, device in
            guard let ctx else { return }
            let me = Unmanaged<PresenterController>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { me.deviceAppeared(device) }
        }, ctx)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let result = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
        if result != kIOReturnSuccess {
            status = .error(String(format: "IOHIDManagerOpen failed (0x%08X). Grant Input Monitoring in System Settings.", result))
        }
        batteryTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshBattery() }
        }
    }

    /// Undivert controls so the presenter behaves natively after we quit.
    func stop() {
        queue.sync {
            if let presenter, diverted {
                try? presenter.setDiverted(cid: Self.highlightCID, divert: false)
            }
            diverted = false
            channel?.close()
        }
    }

    // MARK: Discovery

    private func deviceAppeared(_ device: IOHIDDevice) {
        let channel = HIDPPChannel(device: device)
        do { try channel.open() } catch {
            status = .error("Cannot open \(channel.productName): \(error). Grant Input Monitoring in System Settings.")
            return
        }
        channel.removalHandler = { [weak self] in
            DispatchQueue.main.async { self?.channelRemoved(channel) }
        }
        queue.async { [weak self] in self?.attach(channel) }
    }

    private nonisolated func attach(_ channel: HIDPPChannel) {
        var index: UInt8?
        var name: String?
        if channel.isReceiver {
            let receiver = HIDPPReceiver(channel: channel)
            for paired in receiver.boltPairedDevices() where paired.name?.localizedCaseInsensitiveContains("spotlight") == true {
                index = paired.slot
                name = paired.name
                break
            }
        } else if channel.productName.localizedCaseInsensitiveContains("spotlight") {
            index = HIDPPMessage.directDeviceIndex
            name = channel.productName
        }
        guard let index else { channel.close(); return }

        self.channel = channel
        let device = HIDPPDevice(channel: channel, deviceIndex: index)
        presenter = device
        presenterName = name ?? "Spotlight"
        channel.notificationHandler = { [weak self] msg in
            guard let self, msg.deviceIndex == index else { return }
            // Never block the IO thread: hop to our queue for anything that does requests.
            self.queue.async { self.handle(msg) }
        }
        setUpPresenter()
    }

    private nonisolated func setUpPresenter() {
        guard let presenter else { return }
        let name = presenterName
        do {
            _ = try presenter.ping()
            try presenter.setDiverted(cid: Self.highlightCID, divert: true, rawXY: true)
            diverted = true
            let battery = try? presenter.battery()
            DispatchQueue.main.async {
                self.status = .connected(name: name)
                if let battery { self.battery = battery }
            }
        } catch {
            // Usually the device is asleep (HID++ 1.0 error 0x04) — we retry on its next connect notification.
            diverted = false
            DispatchQueue.main.async { self.status = .asleep(name: name) }
        }
    }

    private func channelRemoved(_ removed: HIDPPChannel) {
        queue.async {
            guard self.channel === removed else { return }
            self.channel = nil
            self.presenter = nil
            self.diverted = false
            DispatchQueue.main.async {
                self.status = .searching
                self.battery = nil
                self.setHighlight(false)
            }
        }
    }

    // MARK: Notifications (on `queue`)

    private nonisolated func handle(_ msg: HIDPPMessage) {
        // HID++ 1.0 device connection notification from the receiver (sub-ID 0x41).
        if msg.featureIndex == 0x41 {
            let linkDown = (msg.params.first ?? 0) & 0x40 != 0 // params[0] is the flags byte
            if linkDown {
                diverted = false
                DispatchQueue.main.async { self.status = .asleep(name: self.presenterNameSnapshot); self.setHighlight(false) }
            } else {
                // Diverts are volatile and reset whenever the link drops; re-apply.
                queue.asyncAfter(deadline: .now() + 0.2) { self.setUpPresenter() }
            }
            return
        }
        guard let presenter, let fi = presenter.reprogFeatureIndex,
              let event = ReprogEvent(message: msg, reprogFeatureIndex: fi) else {
            if !diverted { setUpPresenter() } // any traffic means it's awake
            return
        }
        DispatchQueue.main.async {
            switch event {
            case .buttons(let cids):
                self.setHighlight(cids.contains(Self.highlightCID))
            case .rawXY(let dx, let dy):
                if self.highlightHeld { self.moveCursor(dx: dx, dy: dy) }
            }
        }
    }

    private nonisolated var presenterNameSnapshot: String { presenterName }

    // MARK: Main-thread effects

    private func setHighlight(_ held: Bool) {
        guard held != highlightHeld else { return }
        highlightHeld = held
        onHighlight?(held)
    }

    private func moveCursor(dx: Int16, dy: Int16) {
        let fx = Double(dx), fy = Double(dy)
        let magnitude = (fx * fx + fy * fy).squareRoot()
        guard magnitude > 0 else { return }
        // Simple power-curve acceleration: slow motion stays precise, fast swings cover the screen.
        let gain = settings.pointerSpeed * max(1.0, pow(magnitude / 4.0, settings.pointerAcceleration - 1.0))
        guard let current = CGEvent(source: nil)?.location else { return }
        var target = CGPoint(x: current.x + fx * gain, y: current.y + fy * gain)
        target = clampToDisplays(target, fallback: current)

        if AXIsProcessTrusted(), let ev = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                                                  mouseCursorPosition: target, mouseButton: .left) {
            ev.post(tap: .cghidEventTap) // apps see hover/move events
        } else {
            CGWarpMouseCursorPosition(target)
            CGAssociateMouseAndMouseCursorPosition(1)
        }
    }

    private func clampToDisplays(_ p: CGPoint, fallback: CGPoint) -> CGPoint {
        var count: UInt32 = 0
        var id: CGDirectDisplayID = 0
        if CGGetDisplaysWithPoint(p, 1, &id, &count) == .success, count > 0 { return p }
        // Outside every display: clamp into the display we came from.
        guard CGGetDisplaysWithPoint(fallback, 1, &id, &count) == .success, count > 0 else { return fallback }
        let b = CGDisplayBounds(id)
        return CGPoint(x: min(max(p.x, b.minX), b.maxX - 1), y: min(max(p.y, b.minY), b.maxY - 1))
    }

    func refreshBattery() {
        queue.async {
            guard let presenter = self.presenter, self.diverted, let b = try? presenter.battery() else { return }
            DispatchQueue.main.async { self.battery = b }
        }
    }

    private func publish() { onStatusChange?(status, battery) }
}
