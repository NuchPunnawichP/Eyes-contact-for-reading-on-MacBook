# Reading Guide for macOS

Reading Guide is a native SwiftUI macOS application that estimates where you are looking while reading in Preview or Google Chrome. It highlights the current word in yellow and leaves completed words with a soft green tint.

The app processes camera frames, screen captures, OCR, and reading progress locally on the Mac.

## What works

- Finds word-level text rectangles through macOS Accessibility.
- Falls back to ScreenCaptureKit and Vision OCR when accessible text is unavailable.
- Draws a transparent, click-through overlay above Preview and Chrome.
- Provides a mouse-preview mode that works without camera calibration.
- Reconstructs binocular 3D gaze rays from pupil and eye-sphere geometry using a native adaptation of JEOresearch's Webcam3DTracker.
- Uses head-pose compensation, mouse-guided full-screen calibration, ten-frame gaze smoothing, dwell time, and reading-order constraints.
- Saves calibration locally in `UserDefaults`.
- Supports clear prescription glasses, subject to camera visibility and lens reflections.

## Requirements

- macOS 14 or later.
- Xcode 26.6 or a compatible newer Xcode.
- A Mac camera for eye tracking. Mouse preview does not require a camera.
- Accessibility permission.
- Camera permission for eye tracking.
- Screen Recording permission for the OCR fallback.

The app target intentionally has App Sandbox disabled. Reading text coordinates from other applications requires cross-application Accessibility access. Camera images and captured window images are not uploaded or saved.

## Quick start

### Install the packaged app

1. Open [`dist/ReadingGuide-0.2.1.dmg`](dist/ReadingGuide-0.2.1.dmg).
2. Drag **Reading Guide** into **Applications**.
3. Because this development build is ad-hoc signed rather than Apple-notarized, you may need to Control-click the app and choose **Open** on first launch.
4. Grant the permissions shown in the app, then follow the calibration instructions below.

### Run from Xcode

1. Open [`ReadingGuide.xcodeproj`](ReadingGuide.xcodeproj) in Xcode.
2. Select the **ReadingGuide** scheme and **My Mac** destination.
3. Press **Run**.
4. Use the permission card to grant Accessibility, Camera, and Screen Recording access.
5. If macOS asks you to restart the app after granting Screen Recording, stop and run it again from Xcode.
6. Open a text document in Preview or a webpage in Chrome.
7. Choose **Mouse preview**, click **Start tracking**, return to the document, and move the pointer over words to verify text alignment.
8. Return to Reading Guide, choose **Camera**, and select **Calibrate with glasses on**.
9. Use the mouse to move the yellow target into each of the nine screen areas. Look directly at the target and hold it still until the area turns green.
10. Start tracking and return to Preview or Chrome.

For the best result with glasses, avoid a bright lamp directly in front of the lenses, keep the display near eye level, and recalibrate after moving the laptop or changing posture.

### Accessibility still appears disabled

Reading Guide rechecks permissions whenever you return from System Settings. If Accessibility remains orange after you enabled it, quit Reading Guide, remove its old entry from **System Settings › Privacy & Security › Accessibility**, add the exact copy at `/Applications/Reading Guide.app`, turn it on, and reopen the app.

The downloadable development build is ad-hoc signed. macOS may treat a newly rebuilt version as a different app, so Accessibility might need to be granted again after replacing the app. A Developer ID-signed release would retain a stable signing identity across updates.

## Highlight behavior

- Yellow with an orange outline: the word currently under the estimated gaze.
- Green: a word held for the configured dwell duration and marked as read.
- Blue dot: simulated gaze shown only in Mouse preview mode.

The app does not claim to know whether a word was cognitively understood. “Read” means that the stabilized gaze estimate remained on the word long enough and passed the reading-order checks.

## How it works

1. `AccessibilityTextProvider` queries the focused Preview or Chrome window and requests bounds for each text range.
2. `OCRTextProvider` captures only the target window and runs Vision text recognition if Accessibility returns no word rectangles.
3. `EyeTrackerService` extracts pupil, eye-contour, and head-pose landmarks from camera frames.
4. `Webcam3DGazeEstimator` reconstructs an eye sphere for each pupil, averages the two 3D rays, and rejects frames where the eyes disagree.
5. Interactive calibration follows the mouse-controlled target, collects synchronized eye measurements only while the target is held still, and requires coverage across a 3×3 screen grid.
6. `CalibrationSolver` fits the captured gaze rays and head pose to normalized screen coordinates.
7. `ReadingProgressEngine` combines gaze position, dwell time, and plausible forward progress.
8. `ReadingOverlayController` renders highlights in non-interactive panels on every display.

The gaze model is a native Swift adaptation of [JEOresearch/EyeTracker's Webcam3DTracker](https://github.com/JEOresearch/EyeTracker/tree/main/Webcam3DTracker), pinned to commit `34058768fadd360312cdc7152010a39ddcb09115`. The upstream Python prototype uses MediaPipe's 3D face mesh; this macOS build uses Apple's Vision landmarks to keep camera processing local and avoid shipping a Python runtime. The eye-sphere/ray model, binocular averaging, head-motion compensation, and temporal smoothing follow the upstream approach. Its MIT notice is bundled in `ReadingGuide/Resources/ThirdPartyNotices.txt`.

## Build and test from Terminal

The Mac currently has Xcode installed while `xcode-select` points at Command Line Tools. Use `DEVELOPER_DIR` without changing the global developer directory:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild -project ReadingGuide.xcodeproj \
  -scheme ReadingGuide \
  -destination 'platform=macOS' \
  build
```

Run unit tests:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild test \
  -project ReadingGuide.xcodeproj \
  -scheme ReadingGuide \
  -destination 'platform=macOS'
```

The tests cover 3D eye-sphere ray reconstruction, binocular averaging, interactive screen-coverage enforcement, dwell-time confirmation, gaze interruption, document changes, insufficient calibration data, and recovery of a known synthetic gaze mapping.

## Manual validation checklist

- Preview: selectable PDF text aligns with the mouse-preview marker at 100% and a changed zoom level.
- Preview: a scanned PDF activates OCR and follows scrolling.
- Chrome: normal webpage text aligns before and after scrolling.
- Camera: both pupils are found with glasses on and with normal room lighting.
- Calibration: move and hold the mouse-guided target in all nine grid areas; each area turns green and camera status changes to **Tracking**.
- Overlay: clicking, selecting text, scrolling, and keyboard input still reach Preview or Chrome.
- Permissions: denial produces an actionable message and the app remains usable in Mouse preview where possible.
- Multiple displays: overlay rectangles stay on the source display. Camera calibration currently maps gaze to the main display.

## Known limitations

- A built-in webcam provides an estimate, not laboratory-grade eye tracking. Word-level precision varies with lens reflections, camera angle, font size, and posture. Webcam3DTracker is itself described by its author as a prototype.
- Eye calibration currently targets the main display.
- Reading order is optimized for English and other left-to-right layouts.
- Accessibility structures differ between websites and PDFs; OCR is slower and may misrecognize very small or stylized text.
- Hardware and system-permission behavior cannot be fully automated by unit tests and must be checked interactively.
