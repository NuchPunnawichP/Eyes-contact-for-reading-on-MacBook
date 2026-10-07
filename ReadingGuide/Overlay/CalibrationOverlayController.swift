import AppKit

@MainActor
final class CalibrationOverlayController {
    private var panel: NSPanel?
    private var canvas: CalibrationCanvas?

    func show(on screen: NSScreen) {
        let canvas = CalibrationCanvas(frame: CGRect(origin: .zero, size: screen.frame.size))
        let panel = NSPanel(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false,
            screen: screen
        )
        panel.contentView = canvas
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.ignoresMouseEvents = true
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.orderFrontRegardless()
        self.canvas = canvas
        self.panel = panel
        NSCursor.hide()
    }

    func updateInteractive(
        target: CGPoint,
        completedAreas: Set<Int>,
        currentArea: Int,
        areaProgress: Double
    ) {
        canvas?.normalizedTarget = target
        canvas?.completedAreas = completedAreas
        canvas?.currentArea = currentArea
        canvas?.areaProgress = areaProgress
        canvas?.needsDisplay = true
    }

    func close() {
        panel?.close()
        panel = nil
        canvas = nil
        NSCursor.unhide()
    }
}

@MainActor
private final class CalibrationCanvas: NSView {
    var normalizedTarget = CGPoint(x: 0.5, y: 0.5)
    var completedAreas: Set<Int> = []
    var currentArea = 4
    var areaProgress = 0.0

    override func draw(_ dirtyRect: NSRect) {
        NSColor(calibratedWhite: 0.04, alpha: 0.96).setFill()
        bounds.fill()

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .foregroundColor: NSColor.white,
            .font: NSFont.systemFont(ofSize: 22, weight: .medium),
            .paragraphStyle: paragraph
        ]
        NSString(string: "Move the target with your mouse, look directly at it, then hold still\nAreas captured: \(completedAreas.count) of 9").draw(
            in: CGRect(x: 40, y: bounds.maxY - 100, width: bounds.width - 80, height: 70),
            withAttributes: attributes
        )

        drawCoverageGrid()

        let point = CGPoint(
            x: normalizedTarget.x * bounds.width,
            y: normalizedTarget.y * bounds.height
        )
        NSColor.systemBlue.withAlphaComponent(0.25).setFill()
        NSBezierPath(ovalIn: CGRect(x: point.x - 28, y: point.y - 28, width: 56, height: 56)).fill()
        NSColor.systemYellow.setFill()
        NSBezierPath(ovalIn: CGRect(x: point.x - 9, y: point.y - 9, width: 18, height: 18)).fill()

        let progressPath = NSBezierPath()
        progressPath.appendArc(
            withCenter: point,
            radius: 35,
            startAngle: 90,
            endAngle: 90 - 360 * areaProgress,
            clockwise: true
        )
        progressPath.lineWidth = 4
        NSColor.systemGreen.setStroke()
        progressPath.stroke()
    }

    private func drawCoverageGrid() {
        let gridRect = bounds.insetBy(dx: 54, dy: 54)
        let cellWidth = gridRect.width / CGFloat(InteractiveCalibrationCoverage.gridSize)
        let cellHeight = gridRect.height / CGFloat(InteractiveCalibrationCoverage.gridSize)

        for area in 0..<InteractiveCalibrationCoverage.areaCount {
            let column = area % InteractiveCalibrationCoverage.gridSize
            let row = area / InteractiveCalibrationCoverage.gridSize
            let rect = CGRect(
                x: gridRect.minX + CGFloat(column) * cellWidth,
                y: gridRect.minY + CGFloat(row) * cellHeight,
                width: cellWidth,
                height: cellHeight
            ).insetBy(dx: 5, dy: 5)

            if completedAreas.contains(area) {
                NSColor.systemGreen.withAlphaComponent(0.10).setFill()
                NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12).fill()
            }
            let outline = NSBezierPath(roundedRect: rect, xRadius: 12, yRadius: 12)
            outline.lineWidth = area == currentArea ? 2 : 1
            (area == currentArea
                ? NSColor.systemBlue.withAlphaComponent(0.45)
                : NSColor.white.withAlphaComponent(0.10)).setStroke()
            outline.stroke()
        }
    }
}
