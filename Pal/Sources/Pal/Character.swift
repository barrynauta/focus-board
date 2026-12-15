import AppKit
import Foundation

/// Who steps in. The bear is built in (a puppet that bows). Every other character is a sheet: one PNG of
/// 4 x 4 drawings on a white background, cut into 16 frames while the app runs (see Sheets). Random picks one
/// of them on each visit.
public enum PalCharacter: Hashable, Identifiable, Sendable {
    case bear
    /// A sheet by name (its file name without .png, in a sheets folder) or by full path.
    case sheet(String)
    case random

    public var id: String { setting }

    /// How it is written in a setting: "bear", "random", "panda-bamboo", "~/Pictures/owl.png".
    public var setting: String {
        switch self {
        case .bear: "bear"
        case .random: "random"
        case .sheet(let name): name
        }
    }

    /// For menus: "Bear", "Panda bamboo", "Random".
    public var name: String {
        switch self {
        case .bear: return "Bear"
        case .random: return "Random"
        case .sheet(let name):
            let base = ((name as NSString).lastPathComponent as NSString).deletingPathExtension
            let words = base.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
            return words.prefix(1).uppercased() + words.dropFirst()
        }
    }

    public init(setting: String?) {
        let s = (setting ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch s.lowercased() {
        case "", "bear": self = .bear
        case "random": self = .random
        case "panda": self = .sheet("panda-bamboo")
        default: self = .sheet(s)
        }
    }

    /// The bear, every sheet found now (built in, then your own), and Random.
    @MainActor public static var all: [PalCharacter] { [.bear] + Sheets.names().map { .sheet($0) } + [.random] }

    /// Who really comes: Random picks another one than last time; a sheet that is gone becomes the bear.
    @MainActor func resolve(avoiding last: PalCharacter?) -> PalCharacter {
        switch self {
        case .bear: return .bear
        case .sheet(let name): return Sheets.url(name) == nil ? .bear : self
        case .random:
            let pool = PalCharacter.all.filter { $0 != .random }
            let fresh = pool.filter { $0 != last }
            return (fresh.isEmpty ? pool : fresh).randomElement() ?? .bear
        }
    }
}

/// The pictures of the Pal: from the app bundle, or from shared/Pal/Resources next to these sources when an
/// app runs from a build folder.
enum PalFiles {
    static func url(_ folder: String, _ name: String, _ ext: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: folder) { return url }
        let dev = devResources.appendingPathComponent("\(folder)/\(name).\(ext)")
        return FileManager.default.fileExists(atPath: dev.path) ? dev : nil
    }

    static func folder(_ name: String) -> URL? {
        if let url = Bundle.main.resourceURL?.appendingPathComponent(name), FileManager.default.fileExists(atPath: url.path) { return url }
        let dev = devResources.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: dev.path) ? dev : nil
    }

    static func image(_ folder: String, _ name: String) -> NSImage {
        url(folder, name, "png").flatMap { NSImage(contentsOf: $0) } ?? NSImage()
    }

    private static var devResources: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources").standardizedFileURL
    }
}
