import Foundation

/// 4x4 matrix, column-major (m[12..14] = translation), same layout as Filament and simd.
public struct Mat4: Equatable {
    public var m: [Double]

    public init() {
        m = [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]
    }

    public init(_ values: [Double]) {
        precondition(values.count == 16)
        m = values
    }

    public static func translation(_ x: Double, _ y: Double, _ z: Double) -> Mat4 {
        var out = Mat4()
        out.m[12] = x; out.m[13] = y; out.m[14] = z
        return out
    }

    /// Column-major matrix from translation, quaternion (x, y, z, w) and scale.
    public init(translation t: Vec3, rotation q: Quat, scale s: Vec3) {
        let n = q.normalized
        let x = n.x, y = n.y, z = n.z, w = n.w
        let xx = x * x, yy = y * y, zz = z * z
        let xy = x * y, xz = x * z, yz = y * z
        let wx = w * x, wy = w * y, wz = w * z
        m = [
            (1 - 2 * (yy + zz)) * s.x, (2 * (xy + wz)) * s.x, (2 * (xz - wy)) * s.x, 0,
            (2 * (xy - wz)) * s.y, (1 - 2 * (xx + zz)) * s.y, (2 * (yz + wx)) * s.y, 0,
            (2 * (xz + wy)) * s.z, (2 * (yz - wx)) * s.z, (1 - 2 * (xx + yy)) * s.z, 0,
            t.x, t.y, t.z, 1,
        ]
    }

    public static func * (a: Mat4, b: Mat4) -> Mat4 {
        var out = Mat4()
        for c in 0..<4 {
            for r in 0..<4 {
                var sum = 0.0
                for k in 0..<4 { sum += a.m[k * 4 + r] * b.m[c * 4 + k] }
                out.m[c * 4 + r] = sum
            }
        }
        return out
    }

    public func transform(_ p: Vec3) -> Vec3 {
        Vec3(
            m[0] * p.x + m[4] * p.y + m[8] * p.z + m[12],
            m[1] * p.x + m[5] * p.y + m[9] * p.z + m[13],
            m[2] * p.x + m[6] * p.y + m[10] * p.z + m[14]
        )
    }

    /// Maps a direction from this matrix's space back into its parent space (M^-1 * v).
    /// Used to find the bone-local axis that matches a model-space axis, so head turns are clean
    /// whatever orientation the exporter gave the bone.
    public func inverseDirection(_ v: Vec3) -> Vec3? {
        let a = m[0], b = m[4], c = m[8]
        let d = m[1], e = m[5], f = m[9]
        let g = m[2], h = m[6], i = m[10]
        let det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
        if abs(det) < 1e-9 { return nil }
        let inv = 1 / det
        let r0 = [(e * i - f * h) * inv, (c * h - b * i) * inv, (b * f - c * e) * inv]
        let r1 = [(f * g - d * i) * inv, (a * i - c * g) * inv, (c * d - a * f) * inv]
        let r2 = [(d * h - e * g) * inv, (b * g - a * h) * inv, (a * e - b * d) * inv]
        let out = Vec3(
            r0[0] * v.x + r0[1] * v.y + r0[2] * v.z,
            r1[0] * v.x + r1[1] * v.y + r1[2] * v.z,
            r2[0] * v.x + r2[1] * v.y + r2[2] * v.z
        )
        return out.normalized
    }

    public static func scale(_ x: Double, _ y: Double, _ z: Double) -> Mat4 {
        var out = Mat4()
        out.m[0] = x; out.m[5] = y; out.m[10] = z
        return out
    }

    public func transformDirection(_ v: Vec3) -> Vec3 {
        Vec3(
            m[0] * v.x + m[4] * v.y + m[8] * v.z,
            m[1] * v.x + m[5] * v.y + m[9] * v.z,
            m[2] * v.x + m[6] * v.y + m[10] * v.z
        )
    }

    /// Rotation about an axis by degrees, in the matrix's own space (right-multiply).
    public static func rotation(axis: Vec3, degrees: Double) -> Mat4 {
        let a = axis.normalized
        let th = degrees * Double.pi / 180.0
        let c = cos(th), s = sin(th), t = 1 - c
        var out = Mat4()
        out.m[0] = t * a.x * a.x + c
        out.m[1] = t * a.x * a.y + s * a.z
        out.m[2] = t * a.x * a.z - s * a.y
        out.m[4] = t * a.x * a.y - s * a.z
        out.m[5] = t * a.y * a.y + c
        out.m[6] = t * a.y * a.z + s * a.x
        out.m[8] = t * a.x * a.z + s * a.y
        out.m[9] = t * a.y * a.z - s * a.x
        out.m[10] = t * a.z * a.z + c
        return out
    }
}

public struct Vec3: Equatable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double = 0, _ y: Double = 0, _ z: Double = 0) {
        self.x = x; self.y = y; self.z = z
    }

    public var length: Double { (x * x + y * y + z * z).squareRoot() }

    public var normalized: Vec3 {
        let l = length
        return l < 1e-9 ? Vec3(0, 0, 1) : Vec3(x / l, y / l, z / l)
    }

    public static func + (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x + b.x, a.y + b.y, a.z + b.z) }
    public static func - (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x - b.x, a.y - b.y, a.z - b.z) }
    public static func * (a: Vec3, s: Double) -> Vec3 { Vec3(a.x * s, a.y * s, a.z * s) }
    public static func cross(_ a: Vec3, _ b: Vec3) -> Vec3 {
        Vec3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }
}

public struct Quat: Equatable {
    public var x: Double
    public var y: Double
    public var z: Double
    public var w: Double

    public init(_ x: Double = 0, _ y: Double = 0, _ z: Double = 0, _ w: Double = 1) {
        self.x = x; self.y = y; self.z = z; self.w = w
    }

    public var normalized: Quat {
        let l = (x * x + y * y + z * z + w * w).squareRoot()
        return l < 1e-9 ? Quat() : Quat(x / l, y / l, z / l, w / l)
    }

    /// Shortest-path spherical interpolation, the same result the desktop checks expect.
    public static func slerp(_ a: Quat, _ b: Quat, _ t: Double) -> Quat {
        var q1 = a.normalized
        var q2 = b.normalized
        var dot = q1.x * q2.x + q1.y * q2.y + q1.z * q2.z + q1.w * q2.w
        if dot < 0 {
            q2 = Quat(-q2.x, -q2.y, -q2.z, -q2.w)
            dot = -dot
        }
        if dot > 0.9995 {
            return Quat(
                q1.x + (q2.x - q1.x) * t,
                q1.y + (q2.y - q1.y) * t,
                q1.z + (q2.z - q1.z) * t,
                q1.w + (q2.w - q1.w) * t
            ).normalized
        }
        let theta = acos(min(1, max(-1, dot)))
        let sinTheta = sin(theta)
        let w1 = sin((1 - t) * theta) / sinTheta
        let w2 = sin(t * theta) / sinTheta
        q1 = Quat(q1.x * w1, q1.y * w1, q1.z * w1, q1.w * w1)
        return Quat(
            q1.x + q2.x * w2,
            q1.y + q2.y * w2,
            q1.z + q2.z * w2,
            q1.w + q2.w * w2
        ).normalized
    }
}
