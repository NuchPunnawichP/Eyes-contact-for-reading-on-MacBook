import AppKit
import Foundation
import ScreenCaptureKit
import Vision

@MainActor
final class OCRTextProvider {
    func snapshot(for application: NSRunningApplication) async -> TextSnapshot? {
        guard PermissionManager.hasScreenRecordingPermission else { return nil }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let window = content.windows
                .filter({ $0.owningApplication?.processID == application.processIdentifier })
                .max(by: { area($0.frame) < area($1.frame) }) else {
                return nil
            }

            let scale = windowScale(for: window.frame)
            let configuration = SCStreamConfiguration()
            configuration.width = max(1, Int(window.frame.width * scale))
            configuration.height = max(1, Int(window.frame.height * scale))
            configuration.showsCursor = false
            configuration.ignoreShadowsSingleWindow = true
            configuration.captureResolution = .best

            let filter = SCContentFilter(desktopIndependentWindow: window)
            let image = try await SCScreenshotManager.captureImage(
                contentFilter: filter,
                configuration: configuration
            )
            return recognize(image: image, in: window, application: application)
        } catch {
            return nil
        }
    }

    private func recognize(image: CGImage, in window: SCWindow, application: NSRunningApplication) -> TextSnapshot? {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        request.minimumTextHeight = 0.009

        let handler = VNImageRequestHandler(cgImage: image)
        do {
            try handler.perform([request])
        } catch {
            return nil
        }

        let sourceTitle = window.title ?? application.localizedName ?? "Captured window"
        let sourceID = "ocr:\(application.processIdentifier):\(sourceTitle)"
        let appKitWindowFrame = convertQuartzRect(window.frame)
        var found: [(String, CGRect)] = []

        for observation in request.results ?? [] {
            guard let candidate = observation.topCandidates(1).first else { continue }
            let text = candidate.string
            text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: [.byWords, .substringNotRequired]) { _, range, _, _ in
                guard let box = try? candidate.boundingBox(for: range)?.boundingBox else { return }
                let frame = CGRect(
                    x: appKitWindowFrame.minX + box.minX * appKitWindowFrame.width,
                    y: appKitWindowFrame.minY + box.minY * appKitWindowFrame.height,
                    width: box.width * appKitWindowFrame.width,
                    height: box.height * appKitWindowFrame.height
                )
                found.append((String(text[range]), frame))
            }
        }

        let sorted = found
            .filter { $0.1.width > 1 && $0.1.height > 3 }
            .sorted { lhs, rhs in
                let tolerance: CGFloat = max(5, min(lhs.1.height, rhs.1.height) * 0.55)
                if abs(lhs.1.midY - rhs.1.midY) > tolerance {
                    return lhs.1.midY > rhs.1.midY
                }
                return lhs.1.minX < rhs.1.minX
            }

        guard !sorted.isEmpty else { return nil }
        let words = sorted.enumerated().map { index, item in
            WordRegion(text: item.0, frame: item.1, order: index, sourceID: sourceID)
        }
        return TextSnapshot(
            sourceName: "\(application.localizedName ?? "App") — \(sourceTitle)",
            sourceID: sourceID,
            words: words
        )
    }

    private func convertQuartzRect(_ rect: CGRect) -> CGRect {
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
    }

    private func windowScale(for frame: CGRect) -> CGFloat {
        NSScreen.screens.first(where: { $0.frame.intersects(convertQuartzRect(frame)) })?.backingScaleFactor ?? 2
    }

    private func area(_ rect: CGRect) -> CGFloat {
        rect.width * rect.height
    }
}
