import AppKit
import Foundation

/// Who steps in: the grizzly in a judo gi, who bows and stands tall, or the panda, who sits, eats bamboo
/// and cheers. Each has its own folder of pictures in Resources/.
public enum PalCharacter: String, CaseIterable, Identifiable, Sendable {
    case bear, panda

    public var id: String { rawValue }
    /// For menus: "Bear", "Panda".
    public var name: String { rawValue.capitalized }
    /// The folder of its pictures, in the app bundle's Resources and in shared/Pal/Resources.
    var folder: String { self == .bear ? "Bear" : "Panda" }

    /// From a setting such as "panda"; anything else is the bear.
    public init(setting: String?) { self = PalCharacter(rawValue: (setting ?? "").lowercased()) ?? .bear }
}

/// The pictures of the Pal: from the app bundle, or from shared/Pal/Resources next to these sources when an
/// app runs from a build folder.
enum PalFiles {
    static func url(_ folder: String, _ name: String, _ ext: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: folder) { return url }
        let dev = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Resources/\(folder)/\(name).\(ext)").standardizedFileURL
        return FileManager.default.fileExists(atPath: dev.path) ? dev : nil
    }

    static func image(_ folder: String, _ name: String) -> NSImage {
        url(folder, name, "png").flatMap { NSImage(contentsOf: $0) } ?? NSImage()
    }
}
