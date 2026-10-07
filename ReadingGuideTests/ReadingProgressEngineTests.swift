import CoreGraphics
import XCTest
@testable import ReadingGuide

@MainActor
final class ReadingProgressEngineTests: XCTestCase {
    func testWordIsMarkedReadOnlyAfterDwellDuration() {
        let engine = ReadingProgressEngine()
        engine.dwellDuration = 0.5
        let word = WordRegion(
            text: "Reading",
            frame: CGRect(x: 100, y: 100, width: 70, height: 20),
            order: 0,
            sourceID: "document"
        )
        let snapshot = TextSnapshot(sourceName: "Test", sourceID: "document", words: [word])
        let start = Date(timeIntervalSince1970: 100)
        let gaze = CGPoint(x: 120, y: 110)

        engine.update(gaze: gaze, snapshot: snapshot, now: start)
        engine.update(gaze: gaze, snapshot: snapshot, now: start.addingTimeInterval(0.49))
        XCTAssertFalse(engine.readWordIDs.contains(word.id))

        engine.update(gaze: gaze, snapshot: snapshot, now: start.addingTimeInterval(0.51))
        XCTAssertTrue(engine.readWordIDs.contains(word.id))
    }

    func testLeavingAWordRestartsDwellTimer() {
        let engine = ReadingProgressEngine()
        engine.dwellDuration = 0.4
        let word = WordRegion(
            text: "Guide",
            frame: CGRect(x: 10, y: 10, width: 50, height: 18),
            order: 0,
            sourceID: "document"
        )
        let snapshot = TextSnapshot(sourceName: "Test", sourceID: "document", words: [word])
        let start = Date(timeIntervalSince1970: 200)

        engine.update(gaze: CGPoint(x: 20, y: 15), snapshot: snapshot, now: start)
        engine.update(gaze: CGPoint(x: 500, y: 500), snapshot: snapshot, now: start.addingTimeInterval(0.3))
        engine.update(gaze: CGPoint(x: 20, y: 15), snapshot: snapshot, now: start.addingTimeInterval(0.5))
        engine.update(gaze: CGPoint(x: 20, y: 15), snapshot: snapshot, now: start.addingTimeInterval(0.7))

        XCTAssertFalse(engine.readWordIDs.contains(word.id))
    }

    func testChangingDocumentClearsProgress() {
        let engine = ReadingProgressEngine()
        engine.dwellDuration = 0.1
        let first = WordRegion(text: "First", frame: CGRect(x: 0, y: 0, width: 50, height: 20), order: 0, sourceID: "one")
        let firstSnapshot = TextSnapshot(sourceName: "One", sourceID: "one", words: [first])
        let start = Date(timeIntervalSince1970: 300)
        engine.update(gaze: CGPoint(x: 10, y: 10), snapshot: firstSnapshot, now: start)
        engine.update(gaze: CGPoint(x: 10, y: 10), snapshot: firstSnapshot, now: start.addingTimeInterval(0.2))
        XCTAssertEqual(engine.readWordIDs.count, 1)

        let secondSnapshot = TextSnapshot(sourceName: "Two", sourceID: "two", words: [])
        engine.update(gaze: nil, snapshot: secondSnapshot, now: start.addingTimeInterval(1))
        XCTAssertTrue(engine.readWordIDs.isEmpty)
    }
}
