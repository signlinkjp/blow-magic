import Foundation

// No.029: where an imported character is placed on the live screen, as pure numbers.
//
// The imported scene used to arrive with its own preview framing: a camera 4 units in front, a
// parent node tilted 12.6° back and yawed 26°, the model centred on the origin and scaled by its
// widest axis. On the live camera that reads as 「画面内不具合」: the character floats in the
// middle of the screen, half of it behind the control panel, leaning away from the viewer, with
// no contact shadow and a mouth anchor that misses the surface the user taps.
//
// This solver keeps the model's height at one world unit (the same normalisation the bundled
// creatures use, so the scene's own lights stay at a sensible distance), puts the feet on a fixed
// line above the panel, pulls back until the widest silhouette and a quarter turn both fit, and
// leaves the camera looking straight at the character.
struct CustomStagePlacement {
    struct Result: Equatable {
        /// World units per model unit.
        var scale: Double
        /// Y of the character's centre (its rig position): feet on `feetY`, one unit above it.
        var rigY: Double
        var feetY: Double
        var cameraDistance: Double
        var fovDegrees: Double
        /// Soft contact shadow size in world units.
        var shadowWidth: Double
        var modelHeight: Double
        var modelWidth: Double
    }

    /// Share of the screen height the character occupies (built-ins: dragon body 33.5%, T-Rex 54%).
    static let heightFraction = 0.50
    /// Where the feet sit, as a fraction from the top. The LIVE panel starts below this.
    static let groundFraction = 0.66
    /// Widest silhouette allowed, as a share of the visible width.
    static let widthFraction = 0.92
    /// The same vertical field of view the built-in stage camera uses.
    static let fovDegrees = 42.0
    /// The model turns around its own centre, so a quarter turn cannot leave it clipped.
    static let yawMargin = 1.06

    static func solve(lo: (x: Double, y: Double, z: Double),
                      hi: (x: Double, y: Double, z: Double),
                      viewWidth: Double, viewHeight: Double) -> Result? {
        let width = hi.x - lo.x, height = hi.y - lo.y, depth = hi.z - lo.z
        guard width.isFinite, height.isFinite, depth.isFinite,
              viewWidth > 1, viewHeight > 1 else { return nil }
        let aspect = viewWidth / viewHeight
        let tanHalf = tan(fovDegrees / 2 * Double.pi / 180)
        guard tanHalf > 0 else { return nil }

        // A model with no height at all (a flat card, a billboard) is fitted by its longest side
        // instead of being left unplaced, which is what an early return used to do.
        let vertical = height > 0.0001 ? height : max(width, depth)
        guard vertical > 0.0001 else { return nil }
        // Height first (a one-unit-tall model), then pull back if the widest silhouette, or the
        // same model turned a quarter, would leave the frame.
        let scale = 1 / vertical
        let widest = max(width, depth) * yawMargin * scale
        var distance = 0.5 / (tanHalf * heightFraction)
        let halfWidth = distance * tanHalf * aspect
        if widest / 2 > halfWidth * widthFraction {
            distance *= (widest / 2) / (halfWidth * widthFraction)
        }
        let halfHeight = distance * tanHalf
        let feetY = -(groundFraction - 0.5) * 2 * halfHeight
        return Result(scale: scale,
                      rigY: feetY + 0.5,
                      feetY: feetY,
                      cameraDistance: distance,
                      fovDegrees: fovDegrees,
                      shadowWidth: max(widest, 0.40) * 1.15,
                      modelHeight: 1,
                      modelWidth: widest)
    }

    /// Screen-space check used by the tests and the importer: where the feet and head land.
    static func screenFractions(_ result: Result, viewHeight: Double) -> (feet: Double, head: Double) {
        guard viewHeight > 1 else { return (0.5, 0.5) }
        let halfHeight = result.cameraDistance * tan(result.fovDegrees / 2 * Double.pi / 180)
        let feet = 0.5 - result.feetY / (2 * halfHeight)
        let head = 0.5 - (result.feetY + result.modelHeight) / (2 * halfHeight)
        return (feet, head)
    }
}
