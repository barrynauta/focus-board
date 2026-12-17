import AppKit
import Pal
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
    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { DoNotDisturb.turnOffNow() }
    }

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
        if let i = args.firstIndex(of: "--plugintest"), i + 1 < args.count {
            // --plugintest <name>: run one plugin from config.json once (downloading it if needed), print the result
            NSApp.setActivationPolicy(.accessory)
            let name = args[i + 1]
            Task {
                guard let p = AppConfig.load().plugins.first(where: { $0.name == name }) else { print("not in config.json: \(name)"); exit(1) }
                switch await Plugins.execute(p, force: true) {
                case .success(let card): print("card: \(card?.title ?? card?.text ?? "(none)")")
                case .failure(let f): print("error: \(f.message)")
                }
                exit(0)
            }
            return
        }
        if let i = args.firstIndex(of: "--screenshots"), i + 1 < args.count {
            NSApp.setActivationPolicy(.accessory)
            let out = URL(fileURLWithPath: args[i + 1])
            Task { @MainActor in await Screenshots.run(to: out); exit(0) }
            return
        }
        if args.contains("--belltest") {
            // the two-minute bell once, then quit
            NSApp.setActivationPolicy(.accessory)
            MainActor.assumeIsolated { BellPresenter.shared.show(text: "Plan the Q1 roadmap with the team\ncoming up in two minutes") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 9) { exit(0) }
            return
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
        MainActor.assumeIsolated {
            Store.shared.start()
            // Screen recordings: made-up events instead of your calendars. Only with a separate data folder.
            let env = ProcessInfo.processInfo.environment
            if env["FOCUSBOARD_DEMO_CALENDAR"] != nil, env["FOCUSBOARD_HOME"] != nil { Screenshots.seedCalendar() }
            // read config.json at each visit: a new "character" counts from the next visit, no restart
            PalPresenter.shared.choose = { PalCharacter(setting: AppConfig.load().character) }
            Sheets.prepare()   // cut new sheets now and make their in-betweens in the background
            BlockReminders.shared.start()
            Plugins.shared.start(Store.shared.config.plugins)
            if Store.shared.config.posture { Posture.shared.start() }
        }
    }
}
