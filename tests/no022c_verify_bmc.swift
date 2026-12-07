import Foundation

@main struct VerifyBMC {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
        for (name, expectedJoints, expectedRigid) in [("trex", 84, 4), ("fire-dragon", 55, 0)] {
            let url = root.appendingPathComponent("ios/BlowMagic/models/\(name).bmc")
            let model = try CreatureModel(data: Data(contentsOf: url))
            precondition(model.jointNodes.count == expectedJoints)
            var affine = 0
            for i in stride(from: 0, to: model.inverseBind.count, by: 16) {
                let v = Array(model.inverseBind[i..<i+16])
                precondition(abs(v[3]) < 1e-5 && abs(v[7]) < 1e-5 && abs(v[11]) < 1e-5 && abs(v[15] - 1) < 1e-5)
                precondition(v[12...14].contains { abs($0) > 1e-5 })
                affine += 1
            }
            let rigid = model.meshes.filter { mesh in mesh.primitives.allSatisfy { $0.weights.allSatisfy { $0 == 0 } } }
            precondition(rigid.count == expectedRigid, "unexpected rigid mesh count \(rigid.count)")
            for mesh in model.meshes where !rigid.contains(where: { $0.node == mesh.node }) {
                for prim in mesh.primitives {
                    for i in stride(from: 0, to: prim.weights.count, by: 4) {
                        let sum = prim.weights[i..<i+4].reduce(0,+)
                        precondition(sum > 0.01, "zero weight in skinned mesh")
                        for j in i..<i+4 where prim.weights[j] > 0 {
                            precondition(Int(prim.joints[j]) < expectedJoints)
                        }
                    }
                }
            }
            print("PASS \(name): \(affine) affine inverse binds; rigid meshes \(rigid.map { $0.name }); skinned weights/indices valid")
        }
    }
}
