import AppKit
import SwiftUI

/// Plugins: small programs in the plugins folder (~/Library/Application Support/FocusBoard/plugins) that
/// Focus Board runs now and then and shows as a card. Only the ones listed under "plugins" in config.json
/// run, so dropping a file in the folder does nothing by itself.
///
/// A plugin is any executable (a shell or Python script, a binary), or a Swift file, which is compiled once
/// (again when it changes) into its cache folder. It prints one JSON object:
///
///     {"title": "...", "subtitle": "...", "text": "...", "image": "/a/local/file.jpg", "link": "https://...",
///      "items": [{"id": "walk", "text": "8,000 steps", "done": false, "detail": "5,210 so far"}]}
///
/// With "items" the card is a checklist: a click on an item runs the plugin again with FOCUSBOARD_ACTION=tick
/// and FOCUSBOARD_ITEM=<id>, and its output replaces the card. "chips" are buttons in a row
/// ([{"id", "text", "color"}]; a click runs it with FOCUSBOARD_ACTION=choose), and "input" a text field
/// ({"id", "placeholder", "button", "lines"}; sending runs it with FOCUSBOARD_ACTION=input and the text in
/// FOCUSBOARD_TEXT). Every field is optional; printing nothing hides the card. The image is a local file: a plugin that shows a
/// picture from the web downloads it into its cache folder first. It gets FOCUSBOARD_CACHE (a folder of its own
/// to keep downloads in) and FOCUSBOARD_OPTION_<NAME> for each entry of "options". A plugin that is not in
/// the folder yet and has a "url" is downloaded from there once. A plugin is a program that runs as you:
/// only list ones you trust.
@MainActor
final class Plugins: ObservableObject {
    static let shared = Plugins()

    struct Card: Decodable, Equatable {
        var title: String?
        var subtitle: String?
        var text: String?
        var image: String?
        var link: String?
        var items: [Item]?
        var chips: [Chip]?
        var input: Input?

        struct Chip: Decodable, Equatable {
            var id: String
            var text: String
            var color: String?
        }

        struct Input: Decodable, Equatable {
            var id: String
            var placeholder: String?
            var button: String?
            var lines: Int?
        }

        struct Item: Decodable, Equatable {
            var id: String
            var text: String
            var done: Bool?
            var detail: String?
        }
    }

    @Published private(set) var cards: [String: Card] = [:]
    @Published private(set) var errors: [String: String] = [:]
    private(set) var config: [AppConfig.PluginConfig] = []
    private var timers: [Timer] = []
    private var running: Set<String> = []

    func start(_ list: [AppConfig.PluginConfig]) {
        timers.forEach { $0.invalidate() }
        timers = []
        config = list
        for p in list {
            run(p)
            let every = max(1, p.everyMinutes ?? 60) * 60
            timers.append(Timer.scheduledTimer(withTimeInterval: every, repeats: true) { _ in
                MainActor.assumeIsolated { Plugins.shared.run(p) }
            })
        }
    }

    func cards(for place: String) -> [(name: String, card: Card)] {
        config.filter { ($0.place ?? "today") == place && !hiddenToday($0.name) }
            .compactMap { p in cards[p.name].map { (p.name, $0) } }
    }

    func refresh(_ name: String) { if let p = config.first(where: { $0.name == name }) { run(p, force: true) } }

    /// A click on a checklist item: flip it on screen at once, then let the plugin decide (its card replaces ours).
    func tick(_ name: String, item: String) {
        guard let p = config.first(where: { $0.name == name }), !running.contains(name) else { return }
        if var c = cards[name], var items = c.items, let i = items.firstIndex(where: { $0.id == item }) {
            items[i].done = !(items[i].done ?? false)
            c.items = items
            cards[name] = c
        }
        run(p, action: ("tick", item, nil))
    }

    /// A click on a chip, or text sent from the card's text field.
    func act(_ name: String, _ action: String, item: String, text: String? = nil) {
        guard let p = config.first(where: { $0.name == name }), !running.contains(name) else { return }
        run(p, action: (action, item, text))
    }

    /// Hide a card until tomorrow (it comes back by itself).
    func hideToday(_ name: String) {
        UserDefaults.standard.set(Self.today, forKey: "plugin.hidden.\(name)")
        objectWillChange.send()
    }
    private func hiddenToday(_ name: String) -> Bool {
        UserDefaults.standard.string(forKey: "plugin.hidden.\(name)") == Self.today
    }
    private static var today: String { ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate]) }

    func run(_ p: AppConfig.PluginConfig, force: Bool = false, action: (String, String, String?)? = nil) {
        guard !running.contains(p.name) else { return }
        running.insert(p.name)
        Task.detached {
            let result = await Self.execute(p, force: force, action: action)
            await MainActor.run {
                let me = Plugins.shared
                me.running.remove(p.name)
                switch result {
                case .success(let card): me.cards[p.name] = card; me.errors[p.name] = nil
                case .failure(let e): me.errors[p.name] = e.message
                    NSLog("Focus Board plugin %@: %@", p.name, e.message)
                }
            }
        }
    }

    struct Failure: Error { var message: String }

    private nonisolated static func execute(_ p: AppConfig.PluginConfig, force: Bool, action: (String, String, String?)? = nil) async -> Result<Card?, Failure> {
        let fm = FileManager.default
        try? fm.createDirectory(at: AppPaths.plugins, withIntermediateDirectories: true)
        var script = find(p.name)
        if script == nil, let s = p.url, let url = URL(string: s), url.scheme == "https" {
            do { script = try await download(url, name: p.name) } catch { return .failure(.init(message: "download failed: \(error.localizedDescription)")) }
        }
        guard let script else { return .failure(.init(message: "not found in \(AppPaths.plugins.path)")) }

        let cache = AppPaths.pluginCache(p.name)
        try? fm.createDirectory(at: cache, withIntermediateDirectories: true)
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["FOCUSBOARD_CACHE"] = cache.path
        if force { env["FOCUSBOARD_FORCE"] = "1" }
        if let (kind, item, text) = action {
            env["FOCUSBOARD_ACTION"] = kind; env["FOCUSBOARD_ITEM"] = item
            if let text { env["FOCUSBOARD_TEXT"] = text }
        }
        for (k, v) in p.options ?? [:] { env["FOCUSBOARD_OPTION_" + k.uppercased().replacingOccurrences(of: "-", with: "_")] = v }

        let proc = Process()
        if script.pathExtension == "swift" {
            // compiled once into the cache folder, and again when the source is newer than the program
            let bin = cache.appendingPathComponent(".program")
            func mtime(_ u: URL) -> Date? { (try? fm.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date }
            if let built = mtime(bin), let src = mtime(script), built >= src {} else {
                let cc = Process()
                cc.executableURL = URL(fileURLWithPath: "/usr/bin/swiftc")
                cc.arguments = ["-O", script.path, "-o", bin.path]
                let ccErr = Pipe()
                cc.standardError = ccErr
                cc.standardOutput = FileHandle.nullDevice
                do { try cc.run() } catch { return .failure(.init(message: "cannot run swiftc: \(error.localizedDescription)")) }
                let msg = Task.detached { ccErr.fileHandleForReading.readDataToEndOfFile() }
                let until = Date().addingTimeInterval(240)
                while cc.isRunning && Date() < until { try? await Task.sleep(nanoseconds: 200_000_000) }
                if cc.isRunning { cc.terminate(); return .failure(.init(message: "compiling took too long")) }
                let text = String(decoding: await msg.value, as: UTF8.self)
                guard cc.terminationStatus == 0 else { return .failure(.init(message: "does not compile: \(text.suffix(300))")) }
            }
            proc.executableURL = bin
        } else if fm.isExecutableFile(atPath: script.path) {
            proc.executableURL = script
        } else {
            // not executable: pick the interpreter by extension
            let interp = ["py": "/usr/bin/python3", "sh": "/bin/zsh", "zsh": "/bin/zsh", "bash": "/bin/bash"][script.pathExtension]
            guard let interp else { return .failure(.init(message: "\(script.lastPathComponent) is not executable")) }
            proc.executableURL = URL(fileURLWithPath: interp)
            proc.arguments = [script.path]
        }
        proc.environment = env
        proc.currentDirectoryURL = cache
        let out = Pipe(), err = Pipe()
        proc.standardOutput = out
        proc.standardError = err
        do { try proc.run() } catch { return .failure(.init(message: error.localizedDescription)) }
        // read while it runs (a full pipe would block it), give up after 60 seconds
        let reader = Task.detached { out.fileHandleForReading.readDataToEndOfFile() }
        let errReader = Task.detached { err.fileHandleForReading.readDataToEndOfFile() }
        let deadline = Date().addingTimeInterval(60)
        while proc.isRunning && Date() < deadline { try? await Task.sleep(nanoseconds: 100_000_000) }
        if proc.isRunning { proc.terminate(); return .failure(.init(message: "took longer than 60 seconds")) }
        let data = await reader.value, errText = String(decoding: await errReader.value, as: UTF8.self)
        guard proc.terminationStatus == 0 else {
            return .failure(.init(message: "exit \(proc.terminationStatus): \(errText.trimmingCharacters(in: .whitespacesAndNewlines).suffix(300))"))
        }
        if data.allSatisfy({ $0 == 10 || $0 == 13 || $0 == 32 }) { return .success(nil) }
        do { return .success(try JSONDecoder().decode(Card.self, from: data)) } catch {
            return .failure(.init(message: "output is not a card: \(String(decoding: data.prefix(200), as: UTF8.self))"))
        }
    }

    private nonisolated static func find(_ name: String) -> URL? {
        let files = (try? FileManager.default.contentsOfDirectory(at: AppPaths.plugins, includingPropertiesForKeys: nil)) ?? []
        return files.first { $0.lastPathComponent == name } ?? files.first { $0.deletingPathExtension().lastPathComponent == name }
    }

    private nonisolated static func download(_ url: URL, name: String) async throws -> URL {
        let (data, resp) = try await URLSession.shared.data(from: url)
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 { throw Failure(message: "HTTP \(h.statusCode)") }
        let ext = url.pathExtension.isEmpty ? "" : "." + url.pathExtension
        let dest = AppPaths.plugins.appendingPathComponent(name + ext)
        try data.write(to: dest)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
        return dest
    }
}

/// The plugin cards for one place in the app.
struct PluginCards: View {
    @ObservedObject var plugins = Plugins.shared
    var place: String

    var body: some View {
        let list = plugins.cards(for: place)
        if !list.isEmpty {
            VStack(spacing: 6) {
                ForEach(list, id: \.name) { PluginCardView(name: $0.name, card: $0.card) }
            }
            .padding(.horizontal, 12).padding(.bottom, 8)
        }
    }
}

struct PluginCardView: View {
    var name: String
    var card: Plugins.Card

    var body: some View {
        Group {
            if let img = image {
                // a picture card: the image as a banner, title and subtitle on a dark fade at the bottom
                Color.clear.frame(height: 130)
                    .overlay { Image(nsImage: img).resizable().aspectRatio(contentMode: .fill) }
                    .overlay(alignment: .bottomLeading) {
                        captions(light: true)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom))
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                captions(light: false)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { if let l = card.link, let u = URL(string: l) { NSWorkspace.shared.open(u) } }
        .help(card.text ?? card.title ?? name)
        .contextMenu {
            if let l = card.link, let u = URL(string: l) { Button("Open") { NSWorkspace.shared.open(u) } }
            Button("Refresh") { Plugins.shared.refresh(name) }
            Button("Hide until tomorrow") { Plugins.shared.hideToday(name) }
        }
    }

    private func captions(light: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if let t = card.title { Text(t).font(.callout.weight(.semibold)).lineLimit(2) }
            if let s = card.subtitle { Text(s).font(.caption2).lineLimit(1).opacity(0.85) }
            if image == nil, let x = card.text { Text(x).font(.caption).lineLimit(4).foregroundStyle(.secondary) }
            if image == nil, let items = card.items, !items.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(items, id: \.id) { it in
                        Button { Plugins.shared.tick(name, item: it.id) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: it.done == true ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(it.done == true ? Color.green : Color.secondary)
                                Text(it.text).font(.caption).strikethrough(it.done == true, color: .secondary)
                                    .foregroundStyle(it.done == true ? .secondary : .primary).lineLimit(1)
                                if let d = it.detail { Text(d).font(.caption2).foregroundStyle(.tertiary).lineLimit(1) }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 4)
            }
            if image == nil, let chips = card.chips, !chips.isEmpty {
                ChipRow(spacing: 5) {
                    ForEach(chips, id: \.id) { c in
                        Button { Plugins.shared.act(name, "choose", item: c.id) } label: {
                            Text(c.text).font(.caption)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(Self.color(c.color).opacity(0.22), in: Capsule())
                                .overlay(Capsule().strokeBorder(Self.color(c.color).opacity(0.45), lineWidth: 0.5))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 5)
            }
            if image == nil, let input = card.input {
                CardInput(name: name, input: input).padding(.top, 5)
            }
        }
        .foregroundStyle(light ? .white : .primary)
        .shadow(color: light ? .black.opacity(0.5) : .clear, radius: 2)
    }

    static func color(_ name: String?) -> Color {
        switch name {
        case "red": .red; case "orange": .orange; case "yellow": .yellow; case "green": .green
        case "mint": .mint; case "teal": .teal; case "cyan": .cyan; case "blue": .blue
        case "indigo": .indigo; case "purple": .purple; case "pink": .pink; case "brown": .brown
        default: .gray
        }
    }

    private var image: NSImage? {
        guard let s = card.image else { return nil }
        if s.hasPrefix("/") || s.hasPrefix("~") { return NSImage(contentsOfFile: NSString(string: s).expandingTildeInPath) }
        if let u = URL(string: s), u.isFileURL { return NSImage(contentsOf: u) }
        return nil
    }
}

/// The text field of a plugin card: sending runs the plugin with FOCUSBOARD_ACTION=input.
struct CardInput: View {
    var name: String
    var input: Plugins.Card.Input
    @State private var text = ""

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            TextField(input.placeholder ?? "", text: $text, axis: .vertical)
                .textFieldStyle(.roundedBorder).font(.caption)
                .lineLimit(1...max(1, input.lines ?? 1))
                .onSubmit { if (input.lines ?? 1) <= 1 { send() } }
            Button(input.button ?? "Send") { send() }
                .controlSize(.small)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .onChange(of: input) { text = "" }
    }

    private func send() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        Plugins.shared.act(name, "input", item: input.id, text: t)
        text = ""
    }
}

/// Lays chips out in rows, wrapping to the next row when one is full.
struct ChipRow: Layout {
    var spacing: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 400
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += row + spacing; row = 0 }
            x += s.width + spacing; row = max(row, s.height)
        }
        return CGSize(width: width, height: y + row)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, row: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += row + spacing; row = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; row = max(row, s.height)
        }
    }
}
