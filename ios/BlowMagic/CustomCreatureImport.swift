import Foundation

// No.025-B: the shipped importer's local half.
//
// The file picker hands over a security-scoped URL; this reads at most `limit` bytes from it in
// chunks (never the whole file blindly), and one local slot keeps the last character. There is
// no network call anywhere in this path, the provider URL is not retained, and the saved bytes
// are re-validated when they are loaded again.
/// `-customGLB <path>`: the CI render workflow asks the app to import a file it has placed in the
/// app's own container, through the same bounded reader and the same release renderer.
enum CustomCreatureLab {
    static var path: String? {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "-customGLB"), index + 1 < args.count else { return nil }
        return args[index + 1]
    }
}

enum CustomImportFile {
    enum Failure: Error { case tooLarge, unreadable }

    static func read(_ url: URL, limit: Int) throws -> Data {
        #if os(iOS)
        // A picked file arrives as a security-scoped URL; a bundle or container URL does not.
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        #endif
        let handle: FileHandle
        do { handle = try FileHandle(forReadingFrom: url) } catch { throw Failure.unreadable }
        defer { try? handle.close() }
        var result = Data()
        while true {
            let chunk: Data?
            do { chunk = try handle.read(upToCount: 65536) } catch { throw Failure.unreadable }
            guard let chunk, !chunk.isEmpty else { break }
            guard chunk.count <= limit - result.count else { throw Failure.tooLarge }
            result.append(chunk)
        }
        guard !result.isEmpty else { throw Failure.unreadable }
        return result
    }
}

/// One explicitly saved local slot; atomic replacement, no retained provider URL.
struct CustomSavedAsset: Codable {
    let bytes: Data
    let glb: Bool
    let anchor: [Double]
    let scale: Double
    /// No.026-E: the rotation the user chose for an imported 3D character. Older slots have no
    /// such key and read back as nil, which means "upright as exported".
    var yaw: Double? = nil

    var valid: Bool {
        bytes.count > 0 && bytes.count <= (glb ? 30 : 15) * 1024 * 1024 &&
            anchor.count == 3 && anchor.allSatisfy { $0.isFinite && (0...1).contains($0) } &&
            scale.isFinite && (0.2...0.85).contains(scale) &&
            (yaw.map { $0.isFinite && (-180...180).contains($0) } ?? true)
    }

    static func url(in directory: URL? = nil) throws -> URL {
        let base = try directory ?? FileManager.default.url(for: .applicationSupportDirectory,
                                                            in: .userDomainMask,
                                                            appropriateFor: nil, create: true)
        return base.appendingPathComponent("custom-character-v1.plist")
    }

    func save(into directory: URL? = nil) throws {
        guard valid else { throw CocoaError(.fileWriteUnknown) }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let target = try Self.url(in: directory)
        var options: Data.WritingOptions = [.atomic]
        #if os(iOS)
        options.insert(.completeFileProtectionUntilFirstUserAuthentication)
        #endif
        try encoder.encode(self).write(to: target, options: options)
        var resource = target
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? resource.setResourceValues(values)
    }

    static func load(from directory: URL? = nil) throws -> CustomSavedAsset {
        let data = try CustomImportFile.read(url(in: directory), limit: 31 * 1024 * 1024)
        let item = try PropertyListDecoder().decode(Self.self, from: data)
        guard item.valid else { throw CocoaError(.fileReadCorruptFile) }
        return item
    }

    static func delete(in directory: URL? = nil) throws {
        let target = try url(in: directory)
        if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
    }
}
