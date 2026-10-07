import AppKit
import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    @Published var isRunning = false
    @Published var trackingMode: TrackingMode = .eyes {
        didSet {
            if isRunning {
                trackingMode == .eyes ? eyeTracker.start() : eyeTracker.stop()
            }
        }
    }
    @Published var accessibilityGranted = PermissionManager.hasAccessibilityPermission
    @Published var cameraGranted = PermissionManager.hasCameraPermission
    @Published var screenRecordingGranted = PermissionManager.hasScreenRecordingPermission
    @Published var snapshot = TextSnapshot.empty
    @Published var textDetectionMode: TextDetectionMode = .unavailable
    @Published var statusMessage = "Grant permissions, open a document, then start tracking."
    @Published var dwellDuration = 0.48
    @Published private(set) var isCalibrating = false

    let eyeTracker = EyeTrackerService()
    let progress = ReadingProgressEngine()

    private let accessibilityProvider = AccessibilityTextProvider()
    private let ocrProvider = OCRTextProvider()
    private let overlay = ReadingOverlayController()
    private let calibrationOverlay = CalibrationOverlayController()
    private var timer: Timer?
    private var lastTextScan = Date.distantPast
    private var lastOCRScan = Date.distantPast
    private var lastExternalApplication: NSRunningApplication?
    private var calibrationTask: Task<Void, Never>?
    private var ocrTask: Task<Void, Never>?

    init() {
        refreshPermissions()
    }

    func applicationDidBecomeActive() {
        let accessibilityWasGranted = accessibilityGranted
        refreshPermissions()

        if accessibilityGranted, !accessibilityWasGranted {
            statusMessage = "Accessibility access granted. You can start tracking."
        }
    }

    func toggleTracking() {
        isRunning ? stopTracking() : startTracking()
    }

    func requestAccessibility() {
        PermissionManager.requestAccessibilityPermission()
        statusMessage = "Enable Reading Guide in System Settings › Privacy & Security › Accessibility."
        schedulePermissionRefresh()
    }

    func requestCamera() {
        Task {
            cameraGranted = await PermissionManager.requestCameraPermission()
            statusMessage = cameraGranted ? "Camera access granted." : "Camera access is required for eye tracking."
            if cameraGranted, isRunning, trackingMode == .eyes {
                eyeTracker.start()
            }
        }
    }

    func requestScreenRecording() {
        screenRecordingGranted = PermissionManager.requestScreenRecordingPermission()
        statusMessage = screenRecordingGranted
            ? "Screen Recording access granted."
            : "Enable Screen Recording for the OCR fallback, then restart Reading Guide."
    }

    func beginCalibration() {
        guard !isCalibrating else { return }
        guard cameraGranted, let screen = NSScreen.main else {
            statusMessage = "Grant camera access before calibrating."
            return
        }
        eyeTracker.start()
        isCalibrating = true
        calibrationTask = Task { [weak self] in
            guard let self else { return }
            calibrationOverlay.show(on: screen)
            var samples: [CalibrationSample] = []
            var coverage = InteractiveCalibrationCoverage()
            var holdAnchor = normalizedMouseLocation(on: screen)
            var stableSince = Date()
            var lastSampleAt = Date.distantPast
            let deadline = Date().addingTimeInterval(45)

            while !Task.isCancelled, !coverage.isComplete, Date() < deadline {
                let now = Date()
                let target = normalizedMouseLocation(on: screen)
                if hypot(target.x - holdAnchor.x, target.y - holdAnchor.y) > 0.012 {
                    holdAnchor = target
                    stableSince = now
                }

                let area = coverage.areaIndex(for: target)
                // Wait longer than the feature averaging window so no samples
                // from the preceding mouse/eye movement leak into this target.
                let hasHeldStill = now.timeIntervalSince(stableSince) >= 0.55
                let canSample = now.timeIntervalSince(lastSampleAt) >= 0.09
                if hasHeldStill, canSample, coverage.progress(in: area) < 1,
                   let features = eyeTracker.averagedRecentFeatures(), features.confidence > 0.42 {
                    samples.append(CalibrationSample(
                        features: features.vector,
                        targetX: target.x,
                        targetY: target.y
                    ))
                    coverage.recordSample(at: target)
                    lastSampleAt = now
                }

                calibrationOverlay.updateInteractive(
                    target: target,
                    completedAreas: coverage.completedAreas,
                    currentArea: area,
                    areaProgress: coverage.progress(in: area)
                )
                try? await Task.sleep(for: .milliseconds(50))
            }

            calibrationOverlay.close()
            isCalibrating = false
            calibrationTask = nil
            guard !Task.isCancelled else { return }
            if coverage.isComplete, eyeTracker.calibrate(using: samples) {
                statusMessage = "Interactive calibration complete. Return to Preview or Chrome and start reading."
            } else {
                let missing = InteractiveCalibrationCoverage.areaCount - coverage.completedAreas.count
                statusMessage = "Calibration needs \(missing) more screen area\(missing == 1 ? "" : "s"). Try again and hold the target in every grid area."
            }
        }
    }

    private func normalizedMouseLocation(on screen: NSScreen) -> CGPoint {
        let location = NSEvent.mouseLocation
        return CGPoint(
            x: min(0.94, max(0.06, (location.x - screen.frame.minX) / screen.frame.width)),
            y: min(0.94, max(0.06, (location.y - screen.frame.minY) / screen.frame.height))
        )
    }

    private func startTracking() {
        refreshPermissions()
        guard accessibilityGranted else {
            requestAccessibility()
            return
        }

        isRunning = true
        progress.dwellDuration = dwellDuration
        statusMessage = "Switch to Preview or Chrome and look at the text."
        if trackingMode == .eyes {
            if cameraGranted {
                eyeTracker.start()
            } else {
                requestCamera()
            }
        }

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick(forceTextScan: true)

        if let lastExternalApplication {
            lastExternalApplication.activate(options: [])
        }
    }

    private func stopTracking() {
        isRunning = false
        timer?.invalidate()
        timer = nil
        eyeTracker.stop()
        overlay.hide()
        statusMessage = "Tracking stopped."
    }

    private func tick(forceTextScan: Bool = false) {
        refreshPermissions()
        progress.dwellDuration = dwellDuration
        rememberFrontmostExternalApplication()

        if forceTextScan || Date().timeIntervalSince(lastTextScan) >= 0.65 {
            lastTextScan = Date()
            refreshText()
        }

        let gaze: CGPoint?
        switch trackingMode {
        case .mouse:
            gaze = NSEvent.mouseLocation
        case .eyes:
            gaze = eyeTracker.gazePoint
        }

        progress.update(gaze: gaze, snapshot: snapshot)
        overlay.show(
            words: snapshot.words,
            currentID: progress.currentWordID,
            readIDs: progress.readWordIDs,
            gazePoint: trackingMode == .mouse ? gaze : nil
        )
        objectWillChange.send()
    }

    private func refreshText() {
        guard let application = lastExternalApplication else {
            snapshot = .empty
            textDetectionMode = .unavailable
            statusMessage = "Activate a Preview document or Chrome webpage."
            return
        }

        if let readable = accessibilityProvider.snapshot(for: application) {
            snapshot = readable
            textDetectionMode = .accessibility
            statusMessage = trackingMode == .eyes && !eyeTracker.isCalibrated
                ? "Text found. Calibrate the camera to begin eye tracking."
                : "Reading text detected."
        } else {
            guard screenRecordingGranted else {
                snapshot = .empty
                textDetectionMode = .unavailable
                statusMessage = "No accessible text found. Grant Screen Recording to enable OCR."
                return
            }
            guard ocrTask == nil else { return }
            guard Date().timeIntervalSince(lastOCRScan) >= 1.5 else { return }
            lastOCRScan = Date()
            statusMessage = "Reading visible text with on-device OCR…"
            ocrTask = Task { [weak self] in
                guard let self else { return }
                let recognized = await ocrProvider.snapshot(for: application)
                guard !Task.isCancelled else { return }
                if let recognized {
                    snapshot = recognized
                    textDetectionMode = .opticalCharacterRecognition
                    statusMessage = "Reading text detected with Vision OCR."
                } else {
                    snapshot = .empty
                    textDetectionMode = .unavailable
                    statusMessage = "No readable text was found in the selected window."
                }
                ocrTask = nil
            }
        }
    }

    private func rememberFrontmostExternalApplication() {
        guard let frontmost = NSWorkspace.shared.frontmostApplication,
              frontmost.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        let supported = ["com.google.Chrome", "com.apple.Preview"]
        if let bundleIdentifier = frontmost.bundleIdentifier, supported.contains(bundleIdentifier) {
            lastExternalApplication = frontmost
        }
    }

    private func refreshPermissions() {
        accessibilityGranted = PermissionManager.hasAccessibilityPermission
        cameraGranted = PermissionManager.hasCameraPermission
        screenRecordingGranted = PermissionManager.hasScreenRecordingPermission
    }

    private func schedulePermissionRefresh() {
        Task {
            for _ in 0..<30 {
                try? await Task.sleep(for: .seconds(1))
                refreshPermissions()
                if accessibilityGranted { break }
            }
        }
    }
}
