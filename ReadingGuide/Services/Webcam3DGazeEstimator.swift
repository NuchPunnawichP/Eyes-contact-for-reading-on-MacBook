import CoreGraphics
import Foundation

/// A native adaptation of JEOresearch's Webcam3DTracker gaze model.
///
/// The original prototype creates a 3D ray from each iris to an estimated eye
/// sphere, averages the two rays, compensates for head pose, and smooths the
/// result. Vision supplies eye contours and pupil centers on macOS, so this
/// implementation reconstructs a unit eye sphere from that geometry before
/// applying the same binocular-ray model.
struct Webcam3DEyeGeometry: Sendable {
    let outline: [CGPoint]
    let pupil: CGPoint
}

struct Webcam3DVector: Equatable, Sendable {
    let x: Double
    let y: Double
    let z: Double

    static func + (lhs: Self, rhs: Self) -> Self {
        Self(x: lhs.x + rhs.x, y: lhs.y + rhs.y, z: lhs.z + rhs.z)
    }

    var length: Double {
        sqrt(x * x + y * y + z * z)
    }

    var normalized: Self? {
        let magnitude = length
        guard magnitude > 1e-9 else { return nil }
        return Self(x: x / magnitude, y: y / magnitude, z: z / magnitude)
    }

    func dot(_ other: Self) -> Double {
        x * other.x + y * other.y + z * other.z
    }
}

enum Webcam3DGazeEstimator {
    static func features(
        leftEye: Webcam3DEyeGeometry,
        rightEye: Webcam3DEyeGeometry,
        headYaw: Double,
        headPitch: Double,
        faceScale: Double,
        detectionConfidence: Double
    ) -> GazeFeatures? {
        guard let leftRay = gazeRay(for: leftEye),
              let rightRay = gazeRay(for: rightEye),
              let combinedRay = (leftRay + rightRay).normalized else {
            return nil
        }

        // Binocular disagreement is a useful rejection signal for lens glare,
        // blinking, and one incorrectly detected pupil.
        let agreement = max(0, min(1, leftRay.dot(rightRay)))
        let confidence = max(0, min(1, detectionConfidence * agreement))

        return GazeFeatures(
            rayYaw: atan2(combinedRay.x, -combinedRay.z),
            rayPitch: atan2(combinedRay.y, hypot(combinedRay.x, combinedRay.z)),
            headYaw: headYaw,
            headPitch: headPitch,
            faceScale: faceScale,
            confidence: confidence
        )
    }

    static func gazeRay(for eye: Webcam3DEyeGeometry) -> Webcam3DVector? {
        guard eye.outline.count >= 4 else { return nil }

        let xs = eye.outline.map { Double($0.x) }
        let ys = eye.outline.map { Double($0.y) }
        guard let minX = xs.min(), let maxX = xs.max(),
              let minY = ys.min(), let maxY = ys.max() else { return nil }

        let halfWidth = (maxX - minX) / 2
        let halfHeight = (maxY - minY) / 2
        guard halfWidth > 1e-5, halfHeight > 1e-5 else { return nil }

        let centerX = (minX + maxX) / 2
        let centerY = (minY + maxY) / 2

        // The visible eye opening is smaller than the eyeball. These factors
        // project aperture-relative pupil movement onto a unit sphere while
        // avoiding an unstable tangent near the eyelids.
        var sphereX = ((Double(eye.pupil.x) - centerX) / halfWidth) * 0.58
        var sphereY = ((Double(eye.pupil.y) - centerY) / halfHeight) * 0.38
        sphereX = min(0.92, max(-0.92, sphereX))
        sphereY = min(0.82, max(-0.82, sphereY))

        let radialLimit = 0.94
        let radial = hypot(sphereX, sphereY)
        if radial > radialLimit {
            let scale = radialLimit / radial
            sphereX *= scale
            sphereY *= scale
        }

        // Camera space looks toward -Z. This is the iris point minus the
        // reconstructed sphere center, matching the linked tracker.
        let sphereZ = -sqrt(max(0.01, 1 - sphereX * sphereX - sphereY * sphereY))
        return Webcam3DVector(x: sphereX, y: sphereY, z: sphereZ).normalized
    }
}
