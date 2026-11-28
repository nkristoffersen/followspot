import Foundation
import HIDPP

// hidpp-probe: enumerate Logitech HID++ devices and print what they support.
//   hidpp-probe            list devices, features, battery, controls
//   hidpp-probe --vibrate  also buzz any presenter that supports it
//   hidpp-probe --listen   divert all divertable controls and print events (Ctrl-C to stop)
//   hidpp-probe --debug    print raw reports

setvbuf(stdout, nil, _IOLBF, 0)
let args = Set(CommandLine.arguments.dropFirst())
let debug = args.contains("--debug")

let interfaces = HIDPPDiscovery.currentDevices()
if interfaces.isEmpty {
    print("No Logitech HID++ interfaces found.")
    exit(1)
}

var listeners: [(HIDPPDevice, [ReprogControl])] = []

for hid in interfaces {
    let channel = HIDPPChannel(device: hid)
    channel.debugLogging = debug
    print(String(format: "== %@ (PID 0x%04X, %@)", channel.productName, channel.productID, channel.transport))
    do { try channel.open() } catch {
        print("   open failed: \(error)")
        continue
    }

    if channel.isReceiver {
        for paired in HIDPPReceiver(channel: channel).boltPairedDevices() { print("   paired \(paired)") }
    }
    let indices: [UInt8] = channel.isReceiver ? Array(1...6) : [HIDPPMessage.directDeviceIndex]
    // Presenters sleep aggressively: keep pinging for a while so the user can wake it.
    let waitUntil = Date().addingTimeInterval(args.contains("--wait") ? 45 : 0)
    var awake: [(UInt8, (major: UInt8, minor: UInt8))] = []
    repeat {
        awake = indices.compactMap { i in (try? HIDPPDevice(channel: channel, deviceIndex: i).ping()).map { (i, $0) } }
        if awake.isEmpty && Date() < waitUntil {
            print("   no awake device yet, press a button on the presenter...")
            Thread.sleep(forTimeInterval: 1.5)
        }
    } while awake.isEmpty && Date() < waitUntil
    for (index, version) in awake {
        let dev = HIDPPDevice(channel: channel, deviceIndex: index)
        let name = (try? dev.name()) ?? "?"
        print(String(format: "-- device index 0x%02X: \"%@\" HID++ %d.%d", index, name, version.major, version.minor))

        if let features = try? dev.features() {
            print("   features:")
            for feature in features { print("     \(feature)") }
        }
        if let battery = try? dev.battery() { print("   battery: \(battery)") }
        if let controls = try? dev.reprogControls() {
            print("   controls:")
            for control in controls { print("     \(control)") }
            if args.contains("--listen") || args.contains("--map") { listeners.append((dev, controls)) }
        }
        if args.contains("--vibrate") {
            do {
                try dev.vibrate(length: 3, intensity: 160)
                print("   vibrate: ok")
            } catch { print("   vibrate: \(error)") }
        }
    }
}

if args.contains("--map"), let (dev, controls) = listeners.first, let fi = dev.reprogFeatureIndex {
    // Guided mapping: one physical button at a time.
    let pressed = DispatchSemaphore(value: 0)
    let stateLock = NSLock()
    var seen: [UInt16] = []
    dev.channel.notificationHandler = { msg in
        guard msg.deviceIndex == dev.deviceIndex,
            case .buttons(let cids)? = ReprogEvent(message: msg, reprogFeatureIndex: fi)
        else { return }
        stateLock.lock()
        let isNewPress = seen.isEmpty && !cids.isEmpty
        if isNewPress { seen = cids }
        stateLock.unlock()
        if isNewPress { pressed.signal() }
    }
    for c in controls where c.isDivertable { try? dev.setDiverted(cid: c.cid, divert: true) }
    for name in ["TOP", "MIDDLE", "BOTTOM"] {
        Thread.sleep(forTimeInterval: 1.0)
        stateLock.lock()
        seen = []
        stateLock.unlock()
        print(">>> Press and release the \(name) button once now (10s)...")
        if pressed.wait(timeout: .now() + 10) == .success {
            stateLock.lock()
            let cids = seen
            stateLock.unlock()
            print("    \(name) = \(cids.map { String(format: "0x%04X", $0) })")
        } else {
            print("    \(name) = (nothing received)")
        }
    }
    for c in controls where c.isDivertable { try? dev.setDiverted(cid: c.cid, divert: false) }
    exit(0)
}

if !listeners.isEmpty {
    print("\nListening. Press buttons on the presenter (Ctrl-C to quit; controls are undiverted on exit).")
    for (dev, controls) in listeners {
        guard let fi = dev.reprogFeatureIndex else { continue }
        let t0 = Date()
        dev.channel.notificationHandler = { msg in
            let ts = String(format: "%7.3f", Date().timeIntervalSince(t0))
            guard msg.deviceIndex == dev.deviceIndex else {
                print("   [other dev 0x\(String(msg.deviceIndex, radix: 16))] \(msg)")
                return
            }
            if let ev = ReprogEvent(message: msg, reprogFeatureIndex: fi) {
                switch ev {
                case .buttons(let cids): print("\(ts) buttons: \(cids.map { String(format: "0x%04X", $0) })")
                case .rawXY(let dx, let dy): print("\(ts) rawXY: \(dx), \(dy)")
                }
            } else {
                print("\(ts) notification: \(msg)")
            }
        }
        for c in controls where c.isDivertable {
            do { try dev.setDiverted(cid: c.cid, divert: true, rawXY: c.supportsRawXY) } catch {
                print(String(format: "   divert 0x%04X failed: %@", c.cid, "\(error)"))
            }
        }
    }
    let cleanup: @convention(c) (Int32) -> Void = { _ in exit(0) }
    signal(SIGINT, cleanup)
    atexit {
        // Best effort: diverts are volatile anyway and reset when the device reconnects.
    }
    let deadline = args.contains("--forever") ? Date.distantFuture : Date().addingTimeInterval(30)
    while Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.5)) }
    for (dev, controls) in listeners {
        for c in controls where c.isDivertable { try? dev.setDiverted(cid: c.cid, divert: false) }
    }
    print("Done (controls undiverted).")
}
