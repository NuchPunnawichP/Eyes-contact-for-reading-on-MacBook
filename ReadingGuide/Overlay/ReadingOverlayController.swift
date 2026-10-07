import AppKit

@MainActor
final class ReadingOverlayController {
    private var panels: [OverlayPanel] = []

    func show(words: [WordRegion], currentID: String?, readIDs: Set<String>, gazePoint: CGPoint?) {
        ensurePanels()
        for panel in panels {
            panel.overlayView.words = words
            panel.overlayView.currentID = currentID
            panel.overlayView.readIDs = readIDs
            panel.overlayView.gazePoint = gazePoint
            panel.overlayView.needsDisplay = true
            panel.orderFrontRegardless()
        }
    }

    func hide() {
        panels.forEach { $0.orderOut(nil) }
    }

    private func ensurePanels() {
        let screens = NSScreen.screens
        if panels.count == screens.count, zip(panels, screens).allSatisfy({ $0.0.screenFrame == $0.1.frame }) {
            return
        }
        panels.forEach { $0.close() }
        panels = screens.map(OverlayPanel.init(screen:))
    }
}

@MainActor
private final class OverlayPanel: NSPanel {
    let overlayView: ReadingOverlayView
    let screenFrame: CGRect

    init(screen: NSScreen) {
        screenFrame = screen.frame
        overlayView = ReadingOverlayView(frame: CGRect(origin: .zero, size: screen.frame.size))
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        setFrame(screen.frame, display: true)
        contentView = overlayView
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.assistiveTechHighWindow)))
        isReleasedWhenClosed = false
        animationBehavior = .none
    }
}

@MainActor
private final class ReadingOverlayView: NSView {
    var words: [WordRegion] = []
    var currentID: String?
    var readIDs: Set<String> = []
    var gazePoint: CGPoint?

    override var isFlipped: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let window else { return }
        let screenOrigin = window.frame.origin

        for word in words where readIDs.contains(word.id) {
            let local = word.frame.offsetBy(dx: -screenOrigin.x, dy: -screenOrigin.y).insetBy(dx: -2, dy: -1)
            guard bounds.intersects(local) else { continue }
            NSColor.systemGreen.withAlphaComponent(0.20).setFill()
            NSBezierPath(roundedRect: local, xRadius: 3, yRadius: 3).fill()
        }

        if let currentID, let word = words.first(where: { $0.id == currentID }) {
            let local = word.frame.offsetBy(dx: -screenOrigin.x, dy: -screenOrigin.y).insetBy(dx: -4, dy: -2)
            if bounds.intersects(local) {
                NSColor.systemYellow.withAlphaComponent(0.40).setFill()
                NSBezierPath(roundedRect: local, xRadius: 4, yRadius: 4).fill()
                NSColor.systemOrange.withAlphaComponent(0.8).setStroke()
                let outline = NSBezierPath(roundedRect: local, xRadius: 4, yRadius: 4)
                outline.lineWidth = 1.5
                outline.stroke()
            }
        }

        if let gazePoint {
            let point = CGPoint(x: gazePoint.x - screenOrigin.x, y: gazePoint.y - screenOrigin.y)
            if bounds.contains(point) {
                let marker = CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8)
                NSColor.systemBlue.withAlphaComponent(0.75).setFill()
                NSBezierPath(ovalIn: marker).fill()
            }
        }
    }
}
