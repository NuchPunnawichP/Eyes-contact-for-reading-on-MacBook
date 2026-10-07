import AppKit
import ApplicationServices
import Foundation

struct AccessibilityTextProvider {
    private let maximumElements = 2_000
    private let maximumWords = 1_500

    func snapshot(for application: NSRunningApplication) -> TextSnapshot? {
        guard PermissionManager.hasAccessibilityPermission else { return nil }

        let appElement = AXUIElementCreateApplication(application.processIdentifier)
        guard let window: AXUIElement = copyAttribute(appElement, kAXFocusedWindowAttribute) ?? firstWindow(of: appElement) else {
            return nil
        }

        let title: String = copyAttribute(window, kAXTitleAttribute) ?? application.localizedName ?? "Readable window"
        let sourceID = "ax:\(application.processIdentifier):\(title)"
        var rawWords: [(String, CGRect)] = []
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        var visited = 0

        while !queue.isEmpty, visited < maximumElements, rawWords.count < maximumWords {
            let (element, depth) = queue.removeFirst()
            visited += 1

            if let words = words(in: element), !words.isEmpty {
                rawWords.append(contentsOf: words.prefix(maximumWords - rawWords.count))
            }

            if depth < 24, let children: [AXUIElement] = copyAttribute(element, kAXChildrenAttribute) {
                queue.append(contentsOf: children.map { ($0, depth + 1) })
            }
        }

        let visibleWords = rawWords
            .filter { !$0.0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && isPlausible($0.1) }
            .sorted { lhs, rhs in
                let lineTolerance: CGFloat = max(5, min(lhs.1.height, rhs.1.height) * 0.55)
                if abs(lhs.1.midY - rhs.1.midY) > lineTolerance {
                    return lhs.1.midY > rhs.1.midY
                }
                return lhs.1.minX < rhs.1.minX
            }

        guard !visibleWords.isEmpty else { return nil }

        let regions = visibleWords.enumerated().map { index, item in
            WordRegion(text: item.0, frame: item.1, order: index, sourceID: sourceID)
        }
        return TextSnapshot(sourceName: "\(application.localizedName ?? "App") — \(title)", sourceID: sourceID, words: regions)
    }

    private func firstWindow(of appElement: AXUIElement) -> AXUIElement? {
        let windows: [AXUIElement]? = copyAttribute(appElement, kAXWindowsAttribute)
        return windows?.first
    }

    private func words(in element: AXUIElement) -> [(String, CGRect)]? {
        let role: String? = copyAttribute(element, kAXRoleAttribute)
        let acceptedRoles: Set<String> = [
            kAXStaticTextRole as String,
            kAXTextAreaRole as String,
            kAXTextFieldRole as String,
            "AXHeading",
            "AXLink"
        ]
        guard role.map(acceptedRoles.contains) == true else { return nil }

        let text: String? = copyAttribute(element, kAXValueAttribute) ?? copyAttribute(element, kAXTitleAttribute)
        guard let text, !text.isEmpty else { return nil }

        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)
        var result: [(String, CGRect)] = []
        nsText.enumerateSubstrings(in: fullRange, options: [.byWords, .substringNotRequired]) { _, wordRange, _, stop in
            guard result.count < maximumWords else {
                stop.pointee = true
                return
            }
            let token = nsText.substring(with: wordRange)
            if let bounds = bounds(for: wordRange, in: element) {
                result.append((token, convertAccessibilityRect(bounds)))
            }
        }
        return result
    }

    private func bounds(for range: NSRange, in element: AXUIElement) -> CGRect? {
        var cfRange = CFRange(location: range.location, length: range.length)
        guard let rangeValue = AXValueCreate(.cfRange, &cfRange) else { return nil }
        var rawValue: CFTypeRef?
        let error = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            rangeValue,
            &rawValue
        )
        guard error == .success, let rawValue, CFGetTypeID(rawValue) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(rawValue as! AXValue, .cgRect, &rect) else { return nil }
        return rect
    }

    private func convertAccessibilityRect(_ rect: CGRect) -> CGRect {
        // Accessibility uses a top-left global origin; AppKit uses bottom-left.
        let primaryTop = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
    }

    private func isPlausible(_ rect: CGRect) -> Bool {
        guard rect.width > 1, rect.height > 3, rect.width < 2_000, rect.height < 300 else { return false }
        return NSScreen.screens.contains { $0.frame.intersects(rect) }
    }

    private func copyAttribute<T>(_ element: AXUIElement, _ attribute: String) -> T? {
        var rawValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &rawValue) == .success else { return nil }
        return rawValue as? T
    }
}
