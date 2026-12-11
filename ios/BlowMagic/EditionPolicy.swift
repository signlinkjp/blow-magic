import Foundation
// Proposed matrix, not a purchase entitlement. Local preview is ignored in Release.
// internalBuild is compiled in only for internal TestFlight verification builds
// (BLOWMAGIC_INTERNAL_BETA) and is never part of an App Store build.
enum EditionPolicy {
    static func pro(debug:Bool,preview:Bool,verifiedPurchase:Bool=false,internalBuild:Bool=false)->Bool {verifiedPurchase || internalBuild || (debug && preview)}
    static func creature(_ requested:Int,pro:Bool)->Int {switch requested {case 0,1:return requested;case 2:return pro ? 2:1;default:return 0}}
    static func video(pro:Bool)->Bool {pro}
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
    static var pro:Bool {EditionPolicy.pro(debug:debug,preview:UserDefaults.standard.object(forKey:"magic.previewPro") as? Bool ?? true,internalBuild:internalBuild)}
    static func creature(_ requested:Int)->Int{EditionPolicy.creature(requested,pro:pro)}
    static var video:Bool {EditionPolicy.video(pro:pro)}
}
