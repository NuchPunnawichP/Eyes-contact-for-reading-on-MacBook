import AppKit
import Foundation

struct WordRegion: Identifiable, Equatable, Sendable {
    let id: String
    let text: String
    let frame: CGRect
    let order: Int

    init(text: String, frame: CGRect, order: Int, sourceID: String) {
        self.text = text
        self.frame = frame
        self.order = order
        self.id = "\(sourceID):\(order):\(text):\(Int(frame.minX)):\(Int(frame.minY))"
    }
}

struct TextSnapshot: Equatable, Sendable {
    let sourceName: String
    let sourceID: String
    let words: [WordRegion]

    static let empty = TextSnapshot(sourceName: "No readable window", sourceID: "none", words: [])
}

enum TrackingMode: String, CaseIterable, Identifiable {
    case eyes = "Camera"
    case mouse = "Mouse preview"

    var id: Self { self }
}

enum TextDetectionMode: String, Sendable {
    case accessibility = "Accessibility"
    case opticalCharacterRecognition = "Vision OCR"
    case unavailable = "Waiting"
}

struct GazeFeatures: Equatable, Sendable {
    let rayYaw: Double
    let rayPitch: Double
    let headYaw: Double
    let headPitch: Double
    let faceScale: Double
    let confidence: Double

    var vector: [Double] { [1, rayYaw, rayPitch, headYaw, headPitch, faceScale] }
}

struct CalibrationSample: Codable, Sendable {
    let features: [Double]
    let targetX: Double
    let targetY: Double
}

struct InteractiveCalibrationCoverage: Equatable, Sendable {
    static let gridSize = 3
    static let areaCount = gridSize * gridSize
    static let samplesPerArea = 6

    private(set) var sampleCounts = Array(repeating: 0, count: areaCount)

    var completedAreas: Set<Int> {
        Set(sampleCounts.indices.filter { sampleCounts[$0] >= Self.samplesPerArea })
    }

    var isComplete: Bool {
        completedAreas.count == Self.areaCount
    }

    func areaIndex(for target: CGPoint) -> Int {
        let x = min(0.999_999, max(0, target.x))
        let y = min(0.999_999, max(0, target.y))
        let column = Int(x * CGFloat(Self.gridSize))
        let row = Int(y * CGFloat(Self.gridSize))
        return row * Self.gridSize + column
    }

    func progress(in area: Int) -> Double {
        guard sampleCounts.indices.contains(area) else { return 0 }
        return min(1, Double(sampleCounts[area]) / Double(Self.samplesPerArea))
    }

    mutating func recordSample(at target: CGPoint) {
        let area = areaIndex(for: target)
        guard sampleCounts[area] < Self.samplesPerArea else { return }
        sampleCounts[area] += 1
    }
}

struct CalibrationCoefficients: Codable, Sendable {
    let horizontal: [Double]
    let vertical: [Double]

    func normalizedPoint(for features: GazeFeatures) -> CGPoint? {
        let values = features.vector
        guard horizontal.count == values.count, vertical.count == values.count else { return nil }
        return CGPoint(
            x: zip(horizontal, values).reduce(0) { $0 + $1.0 * $1.1 },
            y: zip(vertical, values).reduce(0) { $0 + $1.0 * $1.1 }
        )
    }

    func point(for features: GazeFeatures, on screen: NSScreen) -> CGPoint? {
        guard let normalized = normalizedPoint(for: features) else { return nil }
        let x = min(1, max(0, normalized.x))
        let y = min(1, max(0, normalized.y))
        return CGPoint(
            x: screen.frame.minX + x * screen.frame.width,
            y: screen.frame.minY + y * screen.frame.height
        )
    }
}

enum TrackingStatus: Equatable {
    case stopped
    case starting
    case searchingForFace
    case tracking
    case needsCalibration
    case permissionDenied
    case failed(String)

    var label: String {
        switch self {
        case .stopped: "Stopped"
        case .starting: "Starting camera…"
        case .searchingForFace: "Looking for your eyes…"
        case .tracking: "Tracking"
        case .needsCalibration: "Calibration required"
        case .permissionDenied: "Camera permission denied"
        case .failed(let message): message
        }
    }
}
