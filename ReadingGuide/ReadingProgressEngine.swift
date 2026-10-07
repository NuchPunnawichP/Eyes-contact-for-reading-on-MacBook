import CoreGraphics
import Foundation

@MainActor
final class ReadingProgressEngine: ObservableObject {
    @Published private(set) var currentWordID: String?
    @Published private(set) var readWordIDs: Set<String> = []

    var dwellDuration: TimeInterval = 0.48
    var gazePadding: CGFloat = 13

    private var candidateID: String?
    private var candidateSince: Date?
    private var sourceID: String?
    private var highestConfirmedOrder = -1

    func update(gaze: CGPoint?, snapshot: TextSnapshot, now: Date = Date()) {
        if sourceID != snapshot.sourceID {
            reset(for: snapshot.sourceID)
        }

        guard let gaze else {
            candidateID = nil
            candidateSince = nil
            currentWordID = nil
            return
        }

        let nearby = snapshot.words.filter { word in
            word.frame.insetBy(dx: -gazePadding, dy: -gazePadding).contains(gaze)
        }
        let candidate = nearby.min { lhs, rhs in
            distance(from: gaze, to: lhs.frame) < distance(from: gaze, to: rhs.frame)
        }

        guard let candidate else {
            candidateID = nil
            candidateSince = nil
            currentWordID = nil
            return
        }

        currentWordID = candidate.id
        if candidateID != candidate.id {
            candidateID = candidate.id
            candidateSince = now
            return
        }

        guard let candidateSince, now.timeIntervalSince(candidateSince) >= dwellDuration else { return }

        // Permit rereading earlier words, but only advance persistent progress by a
        // plausible distance. This prevents a noisy gaze sample marking a whole page.
        let maximumForwardJump = max(12, Int(sqrt(Double(snapshot.words.count))))
        if highestConfirmedOrder < 0 || candidate.order <= highestConfirmedOrder + maximumForwardJump {
            readWordIDs.insert(candidate.id)
            highestConfirmedOrder = max(highestConfirmedOrder, candidate.order)
        }
    }

    func reset(for newSourceID: String? = nil) {
        sourceID = newSourceID
        currentWordID = nil
        readWordIDs.removeAll()
        candidateID = nil
        candidateSince = nil
        highestConfirmedOrder = -1
    }

    private func distance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        return hypot(point.x - center.x, point.y - center.y)
    }
}
