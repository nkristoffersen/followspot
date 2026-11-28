import AppKit
import CoreMedia
import OSLog
import ScreenCaptureKit

private let osLog = Logger(subsystem: "com.github.nkristoffersen.followspot", category: "magnifier")

/// Logs to the unified log and to stderr (visible with `open --stderr <file>`).
private enum Log {
    static func notice(_ s: String) {
        osLog.notice("\(s, privacy: .public)")
        fputs("[magnifier] \(s)\n", stderr)
    }
    static func error(_ s: String) {
        osLog.error("\(s, privacy: .public)")
        fputs("[magnifier] ERROR \(s)\n", stderr)
    }
}

/// Streams one display (excluding Followspot's own windows) so the magnifier lens can show a
/// zoomed copy of what is under the cursor. Requires Screen Recording permission.
@MainActor
final class ScreenMagnifier: NSObject {
    /// Latest frame as an IOSurface, usable directly as CALayer contents.
    private(set) var latestFrame: IOSurface?
    private(set) var displayID: CGDirectDisplayID?
    var onFrame: (() -> Void)?
    var onError: ((String) -> Void)?

    private var stream: SCStream?
    private let output = FrameOutput()
    private var startTask: Task<Void, Never>?

    override init() {
        super.init()
        output.onSurface = { [weak self] surface in
            DispatchQueue.main.async {
                guard let self, self.stream != nil else { return }
                if self.latestFrame == nil { Log.notice("first frame") }
                self.latestFrame = surface
                self.onFrame?()
            }
        }
    }

    func start(display id: CGDirectDisplayID) {
        // displayID is set as soon as a start is attempted (even while the stream is still
        // starting, or after a permission failure), so per-frame calls don't restart it.
        guard id != displayID else { return }
        stop()
        displayID = id
        Log.notice("start display \(id) preflight=\(CGPreflightScreenCaptureAccess())")
        guard CGPreflightScreenCaptureAccess() else {
            // Shows the system prompt once; afterwards the user must enable it in System Settings.
            CGRequestScreenCaptureAccess()
            onError?("Magnifier needs Screen Recording permission.")
            return
        }
        startTask = Task { [weak self] in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let self, self.displayID == id,
                    let display = content.displays.first(where: { $0.displayID == id })
                else { return }
                let me = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
                let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
                let config = SCStreamConfiguration()
                let scale = NSScreen.screens.first(where: { $0.displayID == id })?.backingScaleFactor ?? 2
                config.width = Int(CGFloat(display.width) * scale)
                config.height = Int(CGFloat(display.height) * scale)
                config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
                config.pixelFormat = kCVPixelFormatType_32BGRA
                config.showsCursor = false
                config.queueDepth = 6
                let stream = SCStream(filter: filter, configuration: config, delegate: nil)
                try stream.addStreamOutput(self.output, type: .screen, sampleHandlerQueue: self.output.queue)
                try await stream.startCapture()
                Log.notice("capture started \(config.width)x\(config.height)")
                if self.displayID == id { self.stream = stream } else { try? await stream.stopCapture() }
            } catch {
                Log.error("capture failed: \(error)")
                self?.onError?(
                    "Magnifier needs Screen Recording permission (System Settings → Privacy & Security). \(error.localizedDescription)"
                )
            }
        }
    }

    func stop() {
        startTask?.cancel()
        startTask = nil
        if let stream { Task { try? await stream.stopCapture() } }
        stream = nil
        displayID = nil
        latestFrame = nil
    }
}

private final class FrameOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "followspot.magnifier", qos: .userInteractive)
    var onSurface: ((IOSurface) -> Void)?

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
            // Skip idle/blank frames: only "complete" frames carry new pixels.
            let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
            let statusRaw = attachments.first?[.status] as? Int,
            SCFrameStatus(rawValue: statusRaw) == .complete,
            let pixelBuffer = sampleBuffer.imageBuffer,
            let surface = CVPixelBufferGetIOSurface(pixelBuffer)?.takeUnretainedValue()
        else { return }
        onSurface?(unsafeBitCast(surface, to: IOSurface.self))
    }
}
