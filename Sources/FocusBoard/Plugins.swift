import AppKit
import SwiftUI
import CryptoKit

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
        var wheel: Wheel?

        /// A wheel to pick from, drawn by the app in a sheet: rings from the centre out, each with
        /// segments at their own angles (degrees, 0 at the top, clockwise). A click runs the plugin with
        /// FOCUSBOARD_ACTION=choose and the segment's id; "chips" below the wheel do the same.
        struct Wheel: Decodable, Equatable {
            var button: String?
            var title: String?
            var center: String?
            var rings: [Ring]
            var chips: [Chip]?
            var chipsTitle: String?

            struct Ring: Decodable, Equatable {
                var inner: Double
                var outer: Double
                var fontSize: Double?
                var segments: [Segment]
            }

            struct Segment: Decodable, Equatable {
                var id: String
                var text: String
                var color: String?
                var from: Double
                var to: Double
            }
        }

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

    nonisolated static func execute(_ p: AppConfig.PluginConfig, force: Bool, action: (String, String, String?)? = nil) async -> Result<Card?, Failure> {
        let fm = FileManager.default
        try? fm.createDirectory(at: AppPaths.plugins, withIntermediateDirectories: true)
        guard safeName(p.name) else { return .failure(.init(message: "the name must be a plain file name, without / or ..")) }
        var script = find(p.name)
        if script == nil, let s = p.url, let url = URL(string: s), url.scheme == "https" {
            guard let sum = p.sha256, !sum.isEmpty else {
                return .failure(.init(message: "not downloaded: add \"sha256\" for the file at its url (see the README)"))
            }
            do { script = try await download(url, name: p.name, sha256: sum) } catch {
                return .failure(.init(message: "download failed: \((error as? Failure)?.message ?? error.localizedDescription)"))
            }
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

    /// A plugin name becomes a file name in the plugins folder: no folders, no way out of it.
    private nonisolated static func safeName(_ name: String) -> Bool {
        !name.isEmpty && !name.contains("/") && !name.contains("..") && !name.hasPrefix(".")
    }

    private nonisolated static func download(_ url: URL, name: String, sha256: String) async throws -> URL {
        let (data, resp) = try await URLSession.shared.data(from: url)
        if let h = resp as? HTTPURLResponse, h.statusCode != 200 { throw Failure(message: "HTTP \(h.statusCode)") }
        let got = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard got == sha256.lowercased() else {
            throw Failure(message: "the file at the url does not match its sha256, so it was not installed (got \(got))")
        }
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

/// The Check-in tab (14 Dec 2026): the plugin cards with place "checkin" (challenge, feelings, journal,
/// the photo of the day) below each other, so the Today tab keeps its height for the day plan. A card with
/// a wheel shows the wheel itself here, not a button that opens it.
struct CheckInView: View {
    @ObservedObject var plugins = Plugins.shared

    var body: some View {
        let list = plugins.cards(for: "checkin")
        if list.isEmpty {
            VStack(spacing: 8) {
                Spacer()
                Text("No check-in cards. Give a plugin \"place\": \"checkin\" in config.json.")
                    .font(.callout).foregroundStyle(.secondary)
                Spacer()
            }
            .frame(maxWidth: .infinity)
        } else {
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(list, id: \.name) { PluginCardView(name: $0.name, card: $0.card, inlineWheel: true) }
                }
                .padding(.horizontal, 12).padding(.bottom, 8)
            }
        }
    }
}

struct PluginCardView: View {
    var name: String
    var card: Plugins.Card
    var inlineWheel = false
    @State private var showWheel = false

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
            if image == nil, let wheel = card.wheel, inlineWheel {
                WheelSheet(wheel: wheel, embedded: true) { id in
                    Plugins.shared.act(name, "choose", item: id)
                } cancel: {}
                .frame(maxWidth: 460)
                .frame(maxWidth: .infinity)
                .padding(.top, 5)
            } else if image == nil, let wheel = card.wheel {
                Button { showWheel = true } label: {
                    Label(wheel.button ?? "Open the wheel", systemImage: "circle.circle")
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain).padding(.top, 5)
                .sheet(isPresented: $showWheel) {
                    WheelSheet(wheel: wheel) { id in
                        showWheel = false
                        Plugins.shared.act(name, "choose", item: id)
                    } cancel: { showWheel = false }
                }
            }
            if image == nil, let input = card.input {
                CardInput(name: name, input: input).padding(.top, 5)
            }
        }
        .foregroundStyle(light ? .white : .primary)
        .shadow(color: light ? .black.opacity(0.5) : .clear, radius: 2)
    }

    static func color(_ name: String?) -> Color {
        if let n = name, n.hasPrefix("#"), n.count == 7, let v = UInt32(n.dropFirst(), radix: 16) {
            return Color(red: Double(v >> 16 & 0xFF) / 255, green: Double(v >> 8 & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
        }
        return switch name {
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

/// The sheet with a plugin's wheel: hover lights a segment, a click picks it.
struct WheelSheet: View {
    var wheel: Plugins.Card.Wheel
    var embedded = false   // inside a card (Check-in tab): no Cancel, no fixed sheet size
    var pick: (String) -> Void
    var cancel: () -> Void
    @State private var hover: String?

    var body: some View {
        VStack(spacing: 8) {
            if !embedded {
                HStack {
                    Text(wheel.title ?? "Pick one").font(.headline)
                    Spacer()
                    Button("Cancel", action: cancel).keyboardShortcut(.cancelAction).controlSize(.small)
                }
            }
            GeometryReader { geo in
                let size = geo.size
                Canvas { ctx, size in draw(&ctx, size) }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let p): hover = hit(p, size)
                        case .ended: hover = nil
                        }
                    }
                    .onTapGesture(coordinateSpace: .local) { p in if let id = hit(p, size) { pick(id) } }
            }
            .aspectRatio(1, contentMode: .fit)
            if let chips = wheel.chips, !chips.isEmpty {
                if let t = wheel.chipsTitle { Text(t).font(.caption2).foregroundStyle(.secondary) }
                ChipRow(spacing: 5) {
                    ForEach(chips, id: \.id) { c in
                        Button { pick(c.id) } label: {
                            Text(c.text).font(.caption.weight(.medium))
                                .padding(.horizontal, 9).padding(.vertical, 3)
                                .background(PluginCardView.color(c.color).opacity(0.75), in: Capsule())
                                .foregroundStyle(WheelSheet.textColor(c.color))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(embedded ? 0 : 12)
        .frame(width: embedded ? nil : 430, height: embedded ? nil : (wheel.chips?.isEmpty == false ? 560 : 500))
    }

    private func point(_ c: CGPoint, _ r: Double, _ deg: Double) -> CGPoint {
        let a = deg * .pi / 180
        return CGPoint(x: c.x + r * sin(a), y: c.y - r * cos(a))
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2), R = min(size.width, size.height) / 2 - 2
        for ring in wheel.rings {
            for seg in ring.segments {
                var path = Path()
                let steps = max(2, Int((seg.to - seg.from) / 2))
                for i in 0...steps { let d = seg.from + (seg.to - seg.from) * Double(i) / Double(steps)
                    i == 0 ? path.move(to: point(c, R * ring.outer, d)) : path.addLine(to: point(c, R * ring.outer, d)) }
                for i in (0...steps).reversed() { let d = seg.from + (seg.to - seg.from) * Double(i) / Double(steps)
                    path.addLine(to: point(c, R * ring.inner, d)) }
                path.closeSubpath()
                let lit = hover == seg.id
                ctx.fill(path, with: .color(PluginCardView.color(seg.color).opacity(lit ? 1 : 0.88)))
                ctx.stroke(path, with: .color(.white.opacity(0.9)), lineWidth: lit ? 2.5 : 1.2)
                let label = Text(seg.text).font(.system(size: ring.fontSize ?? 10, weight: lit ? .bold : .medium))
                    .foregroundColor(Self.textColor(seg.color))
                let mid = (seg.from + seg.to) / 2, rMid = R * (ring.inner + ring.outer) / 2
                let arc = rMid * (seg.to - seg.from) * .pi / 180 * 0.9, thick = R * (ring.outer - ring.inner) * 0.9
                let deg = { let m = mid.truncatingRemainder(dividingBy: 360); return m < 0 ? m + 360 : m }()
                // along the ring when it fits there, else along the radius; shrink to the larger room if needed
                var fs = ring.fontSize ?? 10
                var resolved = ctx.resolve(label)
                var w = resolved.measure(in: CGSize(width: 600, height: 60)).width
                let radial = w > arc && thick > arc
                let room = radial ? thick : arc
                if w > room {
                    fs = max(7, fs * room / w)
                    resolved = ctx.resolve(Text(seg.text).font(.system(size: fs, weight: lit ? .bold : .medium))
                        .foregroundColor(Self.textColor(seg.color)))
                    w = resolved.measure(in: CGSize(width: 600, height: 60)).width
                }
                var t = ctx
                let p = point(c, rMid, mid)
                t.translateBy(x: p.x, y: p.y)
                if radial {
                    t.rotate(by: .degrees(deg <= 180 ? deg - 90 : deg + 90))  // never upside down
                } else {
                    t.rotate(by: .degrees(deg > 90 && deg < 270 ? deg - 180 : deg))
                }
                t.draw(resolved, at: .zero)
            }
        }
        let inner = (wheel.rings.map(\.inner).min() ?? 0.15) * R
        if inner > 4 {
            let hole = Path(ellipseIn: CGRect(x: c.x - inner, y: c.y - inner, width: inner * 2, height: inner * 2))
            ctx.fill(hole, with: .color(Color(nsColor: .windowBackgroundColor)))
            ctx.stroke(hole, with: .color(.gray.opacity(0.3)), lineWidth: 1)
            if let t = wheel.center {
                let name = hover.flatMap { id in wheel.rings.flatMap(\.segments).first { $0.id == id }?.text }
                ctx.draw(Text(name ?? t).font(.system(size: 10, weight: name == nil ? .regular : .semibold))
                    .foregroundColor(name == nil ? .secondary : .primary), at: c)
            }
        }
    }

    private func hit(_ p: CGPoint, _ size: CGSize) -> String? {
        let c = CGPoint(x: size.width / 2, y: size.height / 2), R = min(size.width, size.height) / 2 - 2
        let dx = p.x - c.x, dy = p.y - c.y
        let f = hypot(dx, dy) / R
        var a = atan2(dx, -dy) * 180 / .pi
        if a < 0 { a += 360 }
        for ring in wheel.rings where f >= ring.inner && f < ring.outer {
            for seg in ring.segments {
                let span = seg.to - seg.from
                let off = (a - seg.from).truncatingRemainder(dividingBy: 360)
                if (off < 0 ? off + 360 : off) < span { return seg.id }
            }
        }
        return nil
    }

    /// Dark text on light colours, white on dark ones.
    static func textColor(_ name: String?) -> Color {
        guard let n = name, n.hasPrefix("#"), n.count == 7, let v = UInt32(n.dropFirst(), radix: 16) else { return .primary }
        let l = 0.299 * Double(v >> 16 & 0xFF) + 0.587 * Double(v >> 8 & 0xFF) + 0.114 * Double(v & 0xFF)
        return l > 150 ? Color.black.opacity(0.85) : .white
    }
}
