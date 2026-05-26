import Cocoa
import AVFoundation

// Borderless NSWindow won't become key by default, which means the view
// never receives key events. Subclass to allow it.
final class MirrorWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class MirrorView: NSView {
    let previewLayer = AVCaptureVideoPreviewLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer = CALayer()
        layer?.backgroundColor = NSColor.black.cgColor
        previewLayer.videoGravity = .resizeAspect
        layer?.addSublayer(previewLayer)
        layoutPreview()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func attach(session: AVCaptureSession) {
        previewLayer.session = session
        // Real-mirror flip.
        if let conn = previewLayer.connection, conn.isVideoMirroringSupported {
            conn.automaticallyAdjustsVideoMirroring = false
            conn.isVideoMirrored = true
        }
    }

    func setZoom(_ zoom: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.transform = CATransform3DMakeScale(zoom, zoom, 1)
        CATransaction.commit()
    }

    private func layoutPreview() {
        // Use bounds + position so a scale transform doesn't fight frame geometry.
        previewLayer.bounds = bounds
        previewLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    override func layout() {
        super.layout()
        layoutPreview()
    }

    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { true }

    override func keyDown(with event: NSEvent) {
        NSApp.terminate(nil)
    }
}

// Analog clock with date label, redrawn once per second.
final class ClockView: NSView {
    private var timer: Timer?
    private let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "EEE, MMM d"
        return f
    }()

    func start() {
        stop()
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.needsDisplay = true
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        needsDisplay = true
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    override var isFlipped: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        // Semi-transparent panel so the clock is readable over the camera.
        NSColor.black.withAlphaComponent(0.45).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 12, yRadius: 12).fill()

        let faceSize = bounds.width
        let face = NSRect(x: 0, y: bounds.height - faceSize, width: faceSize, height: faceSize)
        let center = NSPoint(x: face.midX, y: face.midY)
        let radius = faceSize / 2 - 6

        // Face
        NSColor.white.withAlphaComponent(0.95).setFill()
        let faceCircle = NSBezierPath(ovalIn: NSRect(
            x: center.x - radius, y: center.y - radius,
            width: radius * 2, height: radius * 2
        ))
        faceCircle.fill()
        NSColor.black.setStroke()
        faceCircle.lineWidth = 2
        faceCircle.stroke()

        // Hour ticks
        NSColor.black.setStroke()
        for hour in 0..<12 {
            let angle = CGFloat(hour) * .pi / 6
            let outer = NSPoint(x: center.x + sin(angle) * radius,
                                y: center.y + cos(angle) * radius)
            let inner = NSPoint(x: center.x + sin(angle) * (radius - 7),
                                y: center.y + cos(angle) * (radius - 7))
            let tick = NSBezierPath()
            tick.move(to: outer)
            tick.line(to: inner)
            tick.lineWidth = (hour % 3 == 0) ? 3 : 1.5
            tick.stroke()
        }

        // Hands
        let now = Date()
        let comps = Calendar.current.dateComponents([.hour, .minute, .second], from: now)
        let h = CGFloat(comps.hour ?? 0)
        let m = CGFloat(comps.minute ?? 0)
        let s = CGFloat(comps.second ?? 0)

        let hourAngle   = (h.truncatingRemainder(dividingBy: 12) + m / 60) * .pi / 6
        let minuteAngle = (m + s / 60) * .pi / 30
        let secondAngle = s * .pi / 30

        drawHand(from: center, length: radius * 0.50, angle: hourAngle,   width: 4, color: .black)
        drawHand(from: center, length: radius * 0.78, angle: minuteAngle, width: 2.5, color: .black)
        drawHand(from: center, length: radius * 0.88, angle: secondAngle, width: 1, color: .systemRed)

        // Hub
        NSColor.black.setFill()
        NSBezierPath(ovalIn: NSRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6)).fill()

        // Date label
        let dateString = dateFormatter.string(from: now)
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .medium),
            .foregroundColor: NSColor.white,
            .paragraphStyle: style,
        ]
        let dateRect = NSRect(x: 0, y: 6, width: bounds.width, height: 20)
        (dateString as NSString).draw(in: dateRect, withAttributes: attrs)
    }

    private func drawHand(from center: NSPoint, length: CGFloat, angle: CGFloat,
                          width: CGFloat, color: NSColor) {
        let end = NSPoint(x: center.x + sin(angle) * length,
                          y: center.y + cos(angle) * length)
        let path = NSBezierPath()
        path.move(to: center)
        path.line(to: end)
        path.lineWidth = width
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windows: [NSWindow] = []
    private var views: [MirrorView] = []
    private var clocks: [ClockView] = []
    private var session: AVCaptureSession?
    private var keyMonitor: Any?
    private var pinchMonitor: Any?
    private var clickMonitor: Any?

    // Shared zoom state across all mirror windows.
    private var zoom: CGFloat = AppDelegate.defaultZoom
    private static let minZoom: CGFloat = 1.0
    private static let maxZoom: CGFloat = 8.0
    private static let defaultZoom: CGFloat = 1.25
    private static let zoomKey = "lastZoom"

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Restore last zoom if saved and in-range.
        if let saved = UserDefaults.standard.object(forKey: AppDelegate.zoomKey) as? Double,
           saved >= Double(AppDelegate.minZoom), saved <= Double(AppDelegate.maxZoom) {
            zoom = CGFloat(saved)
        }

        // Belt-and-suspenders: app-level event monitors fire whenever the app
        // receives the event, regardless of first-responder state.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { _ in
            NSApp.terminate(nil)
            return nil
        }
        pinchMonitor = NSEvent.addLocalMonitorForEvents(matching: .magnify) { [weak self] event in
            self?.applyPinch(event.magnification)
            return event
        }
        clickMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { _ in
            NSApp.terminate(nil)
            return nil
        }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            start()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted { self?.start() } else { self?.denied() }
                }
            }
        default:
            denied()
        }
    }

    private func denied() {
        let alert = NSAlert()
        alert.messageText = "Camera access denied"
        alert.informativeText = "Enable camera access for Mirror in System Settings → Privacy & Security → Camera."
        alert.runModal()
        NSApp.terminate(nil)
    }

    private func applyPinch(_ magnification: CGFloat) {
        zoom = max(AppDelegate.minZoom, min(AppDelegate.maxZoom, zoom * (1 + magnification)))
        UserDefaults.standard.set(Double(zoom), forKey: AppDelegate.zoomKey)
        for v in views { v.setZoom(zoom) }
    }

    private func start() {
        guard
            let device = AVCaptureDevice.default(for: .video),
            let input = try? AVCaptureDeviceInput(device: device)
        else {
            let alert = NSAlert()
            alert.messageText = "No camera found"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }

        let session = AVCaptureSession()
        session.sessionPreset = .high
        if session.canAddInput(input) { session.addInput(input) }
        self.session = session

        // One window per display, all sharing the capture session.
        for screen in NSScreen.screens {
            let window = MirrorWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false,
                screen: screen
            )
            window.setFrame(screen.frame, display: false)
            window.level = .normal
            window.isOpaque = true
            window.backgroundColor = .black
            window.hasShadow = false
            window.isReleasedWhenClosed = false
            window.acceptsMouseMovedEvents = true

            let view = MirrorView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.attach(session: session)
            view.setZoom(zoom)
            window.contentView = view

            // Clock overlay in upper-right corner of this display.
            let clockW: CGFloat = 150
            let clockH: CGFloat = 184
            let margin: CGFloat = 24
            let clock = ClockView(frame: NSRect(
                x: screen.frame.width - clockW - margin,
                y: screen.frame.height - clockH - margin,
                width: clockW,
                height: clockH
            ))
            clock.autoresizingMask = [.minXMargin, .minYMargin]
            view.addSubview(clock)
            clock.start()

            windows.append(window)
            views.append(view)
            clocks.append(clock)
        }

        NSApp.presentationOptions = [.hideDock, .hideMenuBar]

        // Show every window. Make the cursor's screen the key window so it
        // receives keyboard focus.
        let cursor = NSEvent.mouseLocation
        let keyIndex = NSScreen.screens.firstIndex(where: { $0.frame.contains(cursor) }) ?? 0
        for (i, window) in windows.enumerated() {
            if i == keyIndex {
                window.makeKeyAndOrderFront(nil)
                window.makeFirstResponder(views[i])
            } else {
                window.orderFrontRegardless()
            }
        }

        NSApp.activate(ignoringOtherApps: true)

        DispatchQueue.global(qos: .userInitiated).async {
            session.startRunning()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let m = keyMonitor { NSEvent.removeMonitor(m) }
        if let m = pinchMonitor { NSEvent.removeMonitor(m) }
        if let m = clickMonitor { NSEvent.removeMonitor(m) }
        for c in clocks { c.stop() }
        session?.stopRunning()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
