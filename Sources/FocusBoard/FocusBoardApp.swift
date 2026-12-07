import AppKit
import SwiftUI

@main
struct FocusBoardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store = Store.shared

    var body: some Scene {
        MenuBarExtra {
            MainView().environmentObject(store)
        } label: {
            if store.focusing {
                Text(store.waitingForNext ? "● next" : "\(store.phase == .work ? "●" : "○") \(clock(store.remaining))")
                    .monospacedDigit()
            } else {
                Image(systemName: "checklist")
            }
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if args.contains("--dump") {
            // print what the app reads, for checking the parser and the quadrant rules
            MainActor.assumeIsolated {
                let st = Store.shared
                st.start()
                for b in st.boards {
                    let items = st.items[b.id] ?? []
                    print("== \(b.id) (\(items.count))")
                    for it in items.prefix(args.contains("--all") ? 999 : 5) {
                        print("  [\(st.quadrant(it.quadrant).name)] \(it.when.map { $0 + " | " } ?? "")\(it.title)")
                    }
                }
            }
            exit(0)
        }
        if let i = args.firstIndex(of: "--selftest"), i + 1 < args.count {
            // tick off the first open item of a COPY of a board file, to check the write path
            let b = Board(id: "test", title: "test", path: URL(fileURLWithPath: args[i + 1]), section: nil)
            if let first = BoardFiles.items(of: b).first {
                do { try BoardFiles.complete(first, in: b); print("ticked: \(first.title)") } catch { print("error: \(error)") }
            }
            exit(0)
        }
        if let i = args.firstIndex(of: "--addtest"), i + 2 < args.count {
            // --addtest <board> <text>: add to Today on the (copied) board
            MainActor.assumeIsolated {
                let st = Store.shared
                st.start()
                st.add(text: args[i + 2], quadrant: st.config.quadrants[1].id, boardID: args[i + 1], toToday: true)
                print(st.error ?? "added; today has \(st.data.today.count), last: \(st.todayItems.last?.title ?? "-")")
            }
            exit(0)
        }
        if let i = args.firstIndex(of: "--matrixpng"), i + 1 < args.count {
            // --matrixpng <file.png>: render the Boards tab (Eisenhower matrix, all boards) to a PNG, for checking the layout
            MainActor.assumeIsolated {
                let store = Store()
                store.start()
                let view = BoardsView(boardID: .constant(BoardsView.all))
                    .environmentObject(store)
                    .frame(width: 680, height: 600)
                    .background(Color(nsColor: .windowBackgroundColor))
                let r = ImageRenderer(content: view)
                r.scale = 2
                if let img = r.nsImage, let tiff = img.tiffRepresentation,
                   let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                    try? png.write(to: URL(fileURLWithPath: args[i + 1]))
                    print("wrote \(args[i + 1])")
                }
                // and the detail popover of the first Schedule item, next to it
                if let it = store.boards.flatMap({ store.items[$0.id] ?? [] }).first(where: { $0.quadrant == store.config.quadrants[1].id }) {
                    let d = ImageRenderer(content: TaskDetail(item: it).environmentObject(store)
                        .background(Color(nsColor: .windowBackgroundColor)))
                    d.scale = 2
                    let out = args[i + 1].replacingOccurrences(of: ".png", with: "-detail.png")
                    if let img = d.nsImage, let tiff = img.tiffRepresentation,
                       let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                        try? png.write(to: URL(fileURLWithPath: out))
                        print("wrote \(out)")
                    }
                }
            }
            exit(0)
        }
        if args.contains("--paltest") {
            NSApp.setActivationPolicy(.accessory)
            MainActor.assumeIsolated { PalPresenter.shared.show(line: PalModel.endLines[0]) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { exit(0) }
            return
        }
        if args.contains("--undotest") {
            // undo every completed entry in the (copied) sidecar
            MainActor.assumeIsolated {
                let st = Store.shared
                st.start()
                for e in st.data.completed { st.uncomplete(e); print(st.error.map { "error: \($0)" } ?? "undone: \(e.title)"); st.error = nil }
                print("today now starts with: \(st.todayItems.prefix(3).map(\.title))")
            }
            exit(0)
        }
        if args.contains("--storetest") {
            // the path the done circle takes: Store.complete on the first Today item (use FOCUSBOARD_* env to point at copies)
            MainActor.assumeIsolated {
                let st = Store.shared
                st.start()
                if let it = st.todayItems.first {
                    st.complete(it)
                    print(st.error.map { "error: \($0)" } ?? "ticked: \(it.title)")
                    print("still in today: \(st.data.today.contains(it.id)), completed: \(st.data.completed.count)")
                } else { print("today empty") }
            }
            exit(0)
        }
        NSApp.setActivationPolicy(.accessory)
        MainActor.assumeIsolated { Store.shared.start() }
    }
}
