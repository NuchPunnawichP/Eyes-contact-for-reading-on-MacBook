import XCTest
@testable import ReadingGuide

final class Webcam3DGazeEstimatorTests: XCTestCase {
    private let outline = [
        CGPoint(x: 0, y: 0.5),
        CGPoint(x: 0.25, y: 1),
        CGPoint(x: 0.75, y: 1),
        CGPoint(x: 1, y: 0.5),
        CGPoint(x: 0.75, y: 0),
        CGPoint(x: 0.25, y: 0)
    ]

    func testCenteredPupilsProduceForwardRay() throws {
        let features = try XCTUnwrap(makeFeatures(pupil: CGPoint(x: 0.5, y: 0.5)))
        XCTAssertEqual(features.rayYaw, 0, accuracy: 0.0001)
        XCTAssertEqual(features.rayPitch, 0, accuracy: 0.0001)
        XCTAssertEqual(features.confidence, 1, accuracy: 0.0001)
    }

    func testPupilMovementChangesRayInTheSameDirection() throws {
        let upperRight = try XCTUnwrap(makeFeatures(pupil: CGPoint(x: 0.72, y: 0.70)))
        XCTAssertGreaterThan(upperRight.rayYaw, 0)
        XCTAssertGreaterThan(upperRight.rayPitch, 0)
    }

    func testBinocularRaysAreAveraged() throws {
        let left = Webcam3DEyeGeometry(outline: outline, pupil: CGPoint(x: 0.35, y: 0.5))
        let right = Webcam3DEyeGeometry(outline: outline, pupil: CGPoint(x: 0.65, y: 0.5))
        let features = try XCTUnwrap(Webcam3DGazeEstimator.features(
            leftEye: left,
            rightEye: right,
            headYaw: 0,
            headPitch: 0,
            faceScale: 0.3,
            detectionConfidence: 1
        ))
        XCTAssertEqual(features.rayYaw, 0, accuracy: 0.0001)
        XCTAssertLessThan(features.confidence, 1)
        XCTAssertGreaterThan(features.confidence, 0.9)
    }

    func testInvalidEyeContourIsRejected() {
        let invalid = Webcam3DEyeGeometry(outline: [], pupil: .zero)
        XCTAssertNil(Webcam3DGazeEstimator.gazeRay(for: invalid))
    }

    private func makeFeatures(pupil: CGPoint) -> GazeFeatures? {
        let eye = Webcam3DEyeGeometry(outline: outline, pupil: pupil)
        return Webcam3DGazeEstimator.features(
            leftEye: eye,
            rightEye: eye,
            headYaw: 0,
            headPitch: 0,
            faceScale: 0.3,
            detectionConfidence: 1
        )
    }
}
