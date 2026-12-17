import Foundation

// No.029: saving to the photo library as a pure decision, so the authorization matrix can be
// tested without the Photos framework.
//
// Build 10 reported 「写真ライブラリへの追加許可が必要です」 on the device for both a photo and
// a video. That message is this app's own, so `requestAuthorization(for: .addOnly)` came back
// denied: an app that had been refused once stays refused until Settings is opened, and the old
// code had no way to say so (it printed the note and stopped) and no read-write fallback.
enum PhotoAccess: String {
    case notDetermined, restricted, denied, authorized, limited

    var grantsWrite: Bool { self == .authorized || self == .limited }
    /// Only Settings can change these.
    var needsSettings: Bool { self == .denied || self == .restricted }
}

enum PhotoSaveLevel: String { case addOnly, readWrite }

enum PhotoSaveStep: Equatable {
    /// Ask for add-only access: the prompt iOS shows is 「写真を追加」, which is all this app needs.
    case requestAddOnly
    /// Add-only is already refused; ask for full access as the fallback.
    case requestReadWrite
    /// Write at this level.
    case write(PhotoSaveLevel)
    /// Nothing can be written until the user changes the app's Photos permission.
    case blocked
}

enum PhotoSave {
    /// The level that may be written at, or nil when neither switch allows it. Used by the caller
    /// after a prompt, and by the tests to pin the matrix.
    static func writeLevel(addOnly: PhotoAccess, readWrite: PhotoAccess) -> PhotoSaveLevel? {
        if addOnly.grantsWrite { return .addOnly }
        if readWrite.grantsWrite { return .readWrite }
        return nil
    }

    /// `addOnly` and `readWrite` are the two authorization states, queried separately because
    /// they are separate switches in Settings.
    static func step(addOnly: PhotoAccess, readWrite: PhotoAccess) -> PhotoSaveStep {
        if addOnly.grantsWrite { return .write(.addOnly) }
        if addOnly == .notDetermined { return .requestAddOnly }
        // add-only is refused or restricted: full access may still have been granted.
        if readWrite.grantsWrite { return .write(.readWrite) }
        if readWrite == .notDetermined { return .requestReadWrite }
        return .blocked
    }

    /// The prompt only appears for a request; a request made while the app is not frontmost is
    /// answered with the current state, so the caller re-checks after the callback either way.
    static func message(for step: PhotoSaveStep) -> String? {
        switch step {
        case .blocked: return "写真の保存が許可されていません。設定アプリで許可してください。"
        default: return nil
        }
    }
}
