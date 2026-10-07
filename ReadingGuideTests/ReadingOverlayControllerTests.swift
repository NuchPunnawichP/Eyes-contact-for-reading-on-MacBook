import Testing
@testable import ReadingGuide

@MainActor
struct ReadingOverlayControllerTests {
    @Test func overlayCanBeCreatedAndHidden() {
        let controller = ReadingOverlayController()

        controller.show(words: [], currentID: nil, readIDs: [], gazePoint: nil)
        controller.hide()
    }
}
