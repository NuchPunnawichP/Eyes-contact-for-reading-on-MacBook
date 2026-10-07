import AppKit
@preconcurrency import AVFoundation
import Foundation
import ImageIO
import Vision

@MainActor
final class EyeTrackerService: NSObject, ObservableObject {
    @Published private(set) var status: TrackingStatus = .stopped
    @Published private(set) var latestFeatures: GazeFeatures?
    @Published private(set) var gazePoint: CGPoint?
    @Published private(set) var isCalibrated = false

    private let session = AVCaptureSession()
    private let output = AVCaptureVideoDataOutput()
    private let videoQueue = DispatchQueue(label: "ReadingGuide.EyeVideo", qos: .userInteractive)
    private var coefficients: CalibrationCoefficients?
    private var smoothedPoint: CGPoint?
    private var featureHistory: [(Date, GazeFeatures)] = []
    private var configured = false
    private static let calibrationKey = "EyeCalibration.webcam3d.v1"
    private static let legacyCalibrationKey = "EyeCalibration.v1"

    override init() {
        super.init()
        loadCalibration()
    }

    func start() {
        guard !session.isRunning else { return }
        guard PermissionManager.hasCameraPermission else {
            status = .permissionDenied
            return
        }
        status = .starting

        do {
            if !configured {
                try configureSession()
                configured = true
            }
            let captureSession = session
            videoQueue.async { [weak self] in
                captureSession.startRunning()
                Task { @MainActor in
                    guard let self else { return }
                    self.status = self.coefficients == nil ? .needsCalibration : .searchingForFace
                }
            }
        } catch {
            status = .failed("Camera unavailable: \(error.localizedDescription)")
        }
    }

    func stop() {
        guard session.isRunning else {
            status = .stopped
            return
        }
        let captureSession = session
        videoQueue.async {
            captureSession.stopRunning()
        }
        latestFeatures = nil
        gazePoint = nil
        status = .stopped
    }

    func calibrate(using samples: [CalibrationSample]) -> Bool {
        guard let solved = CalibrationSolver.solve(samples: samples) else { return false }
        coefficients = solved
        isCalibrated = true
        if let data = try? JSONEncoder().encode(solved) {
            UserDefaults.standard.set(data, forKey: Self.calibrationKey)
        }
        if let latestFeatures {
            updateGaze(using: latestFeatures)
        }
        return true
    }

    func clearCalibration() {
        coefficients = nil
        isCalibrated = false
        gazePoint = nil
        smoothedPoint = nil
        UserDefaults.standard.removeObject(forKey: Self.calibrationKey)
        UserDefaults.standard.removeObject(forKey: Self.legacyCalibrationKey)
        status = session.isRunning ? .needsCalibration : .stopped
    }

    func averagedRecentFeatures() -> GazeFeatures? {
        let timedRecent = recentStableFeatures()
        guard !timedRecent.isEmpty else { return latestFeatures }
        let count = Double(timedRecent.count)
        return GazeFeatures(
            rayYaw: timedRecent.reduce(0) { $0 + $1.rayYaw } / count,
            rayPitch: timedRecent.reduce(0) { $0 + $1.rayPitch } / count,
            headYaw: timedRecent.reduce(0) { $0 + $1.headYaw } / count,
            headPitch: timedRecent.reduce(0) { $0 + $1.headPitch } / count,
            faceScale: timedRecent.reduce(0) { $0 + $1.faceScale } / count,
            confidence: timedRecent.reduce(0) { $0 + $1.confidence } / count
        )
    }

    func recentStableFeatures(maxCount: Int = 14) -> [GazeFeatures] {
        let cutoff = Date().addingTimeInterval(-0.48)
        let candidates = Array(featureHistory
            .filter { $0.0 >= cutoff && $0.1.confidence > 0.42 }
            .map(\.1)
            .suffix(maxCount))
        guard candidates.count >= 5 else { return candidates }

        // Trim the quarter of frames furthest from the median ray. A blink or
        // glasses reflection can still carry a high face confidence, and must
        // not pull an entire calibration target toward the wrong screen row.
        let medianYaw = median(candidates.map(\.rayYaw))
        let medianPitch = median(candidates.map(\.rayPitch))
        let ranked = candidates.sorted {
            hypot($0.rayYaw - medianYaw, $0.rayPitch - medianPitch)
                < hypot($1.rayYaw - medianYaw, $1.rayPitch - medianPitch)
        }
        return Array(ranked.prefix(max(4, Int(Double(ranked.count) * 0.75))))
    }

    private func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2)
            ? (sorted[middle - 1] + sorted[middle]) / 2
            : sorted[middle]
    }

    private func configureSession() throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .medium

        guard let camera = AVCaptureDevice.default(for: .video) else {
            throw EyeTrackerError.noCamera
        }
        let input = try AVCaptureDeviceInput(device: camera)
        guard session.canAddInput(input) else { throw EyeTrackerError.cannotConfigureCamera }
        session.addInput(input)

        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)
        ]
        output.setSampleBufferDelegate(self, queue: videoQueue)
        guard session.canAddOutput(output) else { throw EyeTrackerError.cannotConfigureCamera }
        session.addOutput(output)
    }

    private func accept(features: GazeFeatures?) {
        latestFeatures = features
        guard let features else {
            gazePoint = nil
            status = coefficients == nil ? .needsCalibration : .searchingForFace
            return
        }
        featureHistory.append((Date(), features))
        let cutoff = Date().addingTimeInterval(-1)
        featureHistory.removeAll { $0.0 < cutoff }
        if coefficients == nil {
            status = .needsCalibration
        } else {
            status = .tracking
            // JEOresearch's tracker averages its last ten binocular rays. Our
            // features also retain head pose, so smooth the whole feature set
            // before applying the calibrated screen transform.
            updateGaze(using: averagedRecentFeatures() ?? features)
        }
    }

    private func updateGaze(using features: GazeFeatures) {
        guard let coefficients, let screen = NSScreen.main,
              let measured = coefficients.point(for: features, on: screen) else {
            gazePoint = nil
            return
        }
        if let previous = smoothedPoint {
            let alpha: CGFloat = 0.22
            smoothedPoint = CGPoint(
                x: previous.x + (measured.x - previous.x) * alpha,
                y: previous.y + (measured.y - previous.y) * alpha
            )
        } else {
            smoothedPoint = measured
        }
        gazePoint = smoothedPoint
    }

    private func loadCalibration() {
        guard let data = UserDefaults.standard.data(forKey: Self.calibrationKey),
              let saved = try? JSONDecoder().decode(CalibrationCoefficients.self, from: data) else {
            return
        }
        coefficients = saved
        isCalibrated = true
    }
}

extension EyeTrackerService: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up)
        do {
            try handler.perform([request])
            let features = Self.features(from: request.results?.first)
            Task { @MainActor [weak self] in
                self?.accept(features: features)
            }
        } catch {
            Task { @MainActor [weak self] in
                self?.accept(features: nil)
            }
        }
    }

    nonisolated private static func features(from face: VNFaceObservation?) -> GazeFeatures? {
        guard let face,
              let landmarks = face.landmarks,
              let left = landmarks.leftPupil?.normalizedPoints.first,
              let right = landmarks.rightPupil?.normalizedPoints.first,
              let leftOutline = landmarks.leftEye?.normalizedPoints,
              let rightOutline = landmarks.rightEye?.normalizedPoints else {
            return nil
        }

        let eyeMidpoint = CGPoint(
            x: (left.x + right.x) / 2,
            y: (left.y + right.y) / 2
        )
        let eyeDistance = max(0.001, hypot(left.x - right.x, left.y - right.y))
        let noseTip = landmarks.noseCrest?.normalizedPoints.last
        let geometricYaw = noseTip.map { Double(($0.x - eyeMidpoint.x) / eyeDistance) } ?? 0
        let geometricPitch = noseTip.map { Double((eyeMidpoint.y - $0.y) / eyeDistance) } ?? 0

        return Webcam3DGazeEstimator.features(
            leftEye: Webcam3DEyeGeometry(outline: leftOutline, pupil: left),
            rightEye: Webcam3DEyeGeometry(outline: rightOutline, pupil: right),
            headYaw: face.yaw?.doubleValue ?? geometricYaw,
            headPitch: face.pitch?.doubleValue ?? geometricPitch,
            faceScale: Double(face.boundingBox.width),
            detectionConfidence: Double(face.confidence)
        )
    }
}

private enum EyeTrackerError: LocalizedError {
    case noCamera
    case cannotConfigureCamera

    var errorDescription: String? {
        switch self {
        case .noCamera: "No camera was found."
        case .cannotConfigureCamera: "The camera capture session could not be configured."
        }
    }
}

enum CalibrationSolver {
    static func solve(samples: [CalibrationSample]) -> CalibrationCoefficients? {
        guard let dimension = samples.first?.features.count,
              dimension > 0,
              samples.count >= dimension,
              samples.allSatisfy({ $0.features.count == dimension }) else {
            return nil
        }

        var normal = Array(repeating: Array(repeating: 0.0, count: dimension), count: dimension)
        var targetX = Array(repeating: 0.0, count: dimension)
        var targetY = Array(repeating: 0.0, count: dimension)

        for sample in samples {
            for row in 0..<dimension {
                targetX[row] += sample.features[row] * sample.targetX
                targetY[row] += sample.features[row] * sample.targetY
                for column in 0..<dimension {
                    normal[row][column] += sample.features[row] * sample.features[column]
                }
            }
        }

        // A small ridge term makes calibration stable when glasses or a still head
        // make two facial measurements nearly identical.
        for index in 0..<dimension {
            normal[index][index] += index == 0 ? 0.000_001 : 0.002
        }

        guard let horizontal = solve(normal, targetX),
              let vertical = solve(normal, targetY) else { return nil }
        return CalibrationCoefficients(horizontal: horizontal, vertical: vertical)
    }

    private static func solve(_ matrix: [[Double]], _ vector: [Double]) -> [Double]? {
        var augmented = zip(matrix, vector).map { $0 + [$1] }
        let count = vector.count

        for pivot in 0..<count {
            guard let best = (pivot..<count).max(by: {
                abs(augmented[$0][pivot]) < abs(augmented[$1][pivot])
            }), abs(augmented[best][pivot]) > 1e-10 else { return nil }
            augmented.swapAt(pivot, best)

            let divisor = augmented[pivot][pivot]
            for column in pivot...count {
                augmented[pivot][column] /= divisor
            }
            for row in 0..<count where row != pivot {
                let factor = augmented[row][pivot]
                for column in pivot...count {
                    augmented[row][column] -= factor * augmented[pivot][column]
                }
            }
        }
        return augmented.map { $0[count] }
    }
}
