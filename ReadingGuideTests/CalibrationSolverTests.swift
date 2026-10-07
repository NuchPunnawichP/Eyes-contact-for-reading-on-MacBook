import XCTest
@testable import ReadingGuide

final class CalibrationSolverTests: XCTestCase {
    func testSolverRecoversSyntheticMapping() throws {
        let featureRows: [[Double]] = [
            [1, 0, 0, 0, 0, 0],
            [1, 1, 0, 0, 0, 0],
            [1, 0, 1, 0, 0, 0],
            [1, 0, 0, 1, 0, 0],
            [1, 0, 0, 0, 1, 0],
            [1, 0, 0, 0, 0, 1],
            [1, 1, 1, 0, 0, 0],
            [1, 0, 1, 1, 0, 0],
            [1, 0, 0, 1, 1, 1]
        ]
        let horizontal = [0.12, 0.35, -0.08, 0.22, 0.10, 0.04]
        let vertical = [0.18, -0.06, 0.42, 0.08, 0.16, 0.03]
        let samples = featureRows.map { row in
            CalibrationSample(
                features: row,
                targetX: dot(horizontal, row),
                targetY: dot(vertical, row)
            )
        }

        let result = try XCTUnwrap(CalibrationSolver.solve(samples: samples))
        let testFeatures = GazeFeatures(
            rayYaw: 0.35,
            rayPitch: 0.55,
            headYaw: 0.48,
            headPitch: 0.52,
            faceScale: 0.28,
            confidence: 1
        )
        let predicted = try XCTUnwrap(result.normalizedPoint(for: testFeatures))
        XCTAssertEqual(predicted.x, dot(horizontal, testFeatures.vector), accuracy: 0.015)
        XCTAssertEqual(predicted.y, dot(vertical, testFeatures.vector), accuracy: 0.015)
    }

    func testSolverRejectsInsufficientSamples() {
        let sample = CalibrationSample(features: [1, 0, 0, 0, 0, 0], targetX: 0.5, targetY: 0.5)
        XCTAssertNil(CalibrationSolver.solve(samples: [sample]))
    }

    func testInteractiveCoverageRequiresEveryScreenArea() {
        var coverage = InteractiveCalibrationCoverage()
        for row in 0..<3 {
            for column in 0..<3 {
                let target = CGPoint(
                    x: (Double(column) + 0.5) / 3,
                    y: (Double(row) + 0.5) / 3
                )
                for _ in 0..<InteractiveCalibrationCoverage.samplesPerArea {
                    coverage.recordSample(at: target)
                }
            }
        }
        XCTAssertTrue(coverage.isComplete)
        XCTAssertEqual(coverage.completedAreas.count, 9)
    }

    func testInteractiveCoverageDoesNotOvercountOneArea() {
        var coverage = InteractiveCalibrationCoverage()
        for _ in 0..<100 {
            coverage.recordSample(at: CGPoint(x: 0.5, y: 0.5))
        }
        XCTAssertFalse(coverage.isComplete)
        XCTAssertEqual(coverage.completedAreas, [4])
    }

    private func dot(_ lhs: [Double], _ rhs: [Double]) -> Double {
        zip(lhs, rhs).reduce(0) { $0 + $1.0 * $1.1 }
    }
}
