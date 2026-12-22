import Foundation
// The product matrix: the app itself is free, and PRO is one non-consumable purchase
// (¥300, `jp.signlink.BlowMagic.pro`). The entitlement that decides it arrives from StoreKit
// (`ProStore`) and is passed in as `verifiedPurchase`, so this file stays pure and is the same
// truth table the Android build compiles.
//
//   free  🦖 T-Rex, 🐉 dragon, all six magics (🌪️ 風・🫧 泡・🔥 炎・🧊 氷・💧 水・🌸 花),
//         live & AR camera / photo & video
//   PRO   MY MAGIC CREATURE (importing external data: GLB / PNG / JPEG)
//
// 1.0.1: the dragon and all six magics moved to the free set; PRO is now only the external
// data import (MY MAGIC CREATURE).
//
// internalBuild is compiled in only for internal TestFlight verification builds
// (BLOWMAGIC_INTERNAL_BETA) and is never part of an App Store build.
enum EditionPolicy {
    /// Indices into `Magic.allCases`: 🌪️ 風, 🫧 泡, 🔥 炎, 🧊 氷, 💧 水, 🌸 花.
    /// All six magics are free (1.0.1); PRO no longer gates any spell.
    static let freeMagics:[Int] = [0,1,2,3,4,5]
    static func pro(debug:Bool,preview:Bool,verifiedPurchase:Bool=false,internalBuild:Bool=false)->Bool {verifiedPurchase || internalBuild || (debug && preview)}
    /// 0 = off, 1 = dragon, 2 = T-Rex. Both creatures are free (1.0.1).
    static func creature(_ requested:Int,pro:Bool)->Int {switch requested{case 0:return 0;case 1:return 1;case 2:return 2;default:return 0}}
    static func magic(_ index:Int,pro:Bool)->Bool {freeMagics.contains(index)}
    /// MY MAGIC CREATURE (imported external data: GLB or image) is the PRO feature.
    static func customCreature(pro:Bool)->Bool {pro}
    /// Photo and video capture are part of the free experience; the 15-second cap lives in the
    /// media code. Kept as a gate so a future release can move the limit without touching callers.
    static func video(pro:Bool)->Bool {true}
}
enum MagicEditionAccess {
    static var debug:Bool{
        #if DEBUG
        true
        #else
        false
        #endif
    }
    static var internalBuild:Bool{
        #if BLOWMAGIC_INTERNAL_BETA
        true
        #else
        false
        #endif
    }
    /// Written only from a StoreKit transaction that verified (`ProStore`).
    static var verifiedPurchase:Bool {UserDefaults.standard.bool(forKey:"magic.proEntitlement")}
    static var pro:Bool {EditionPolicy.pro(debug:debug,preview:UserDefaults.standard.object(forKey:"magic.previewPro") as? Bool ?? true,verifiedPurchase:verifiedPurchase,internalBuild:internalBuild)}
    static func creature(_ requested:Int)->Int{EditionPolicy.creature(requested,pro:pro)}
    static func magic(_ index:Int)->Bool{EditionPolicy.magic(index,pro:pro)}
    static var custom:Bool {EditionPolicy.customCreature(pro:pro)}
    static var video:Bool {EditionPolicy.video(pro:pro)}
}
