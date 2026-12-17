import AppKit
import Pal
import SwiftUI

/// `FOCUSBOARD_HOME=<empty folder> FocusBoard --screenshots <out folder>`: fills the empty data folder
/// with made-up tasks, shows each view in a plain window and saves it as a PNG. The calendar shows
/// made-up events; real calendars are not read. Used for the pictures in the README (make_screenshots.sh).
@MainActor
enum Screenshots {
    static func run(to out: URL) async {
        guard ProcessInfo.processInfo.environment["FOCUSBOARD_HOME"] != nil,
              (try? FileManager.default.contentsOfDirectory(atPath: AppPaths.folder.path))?.isEmpty ?? true else {
            print("--screenshots needs FOCUSBOARD_HOME pointing at an empty folder, so real tasks are never touched")
            return
        }
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let store = Store.shared
        store.start()
        seedTasks(store)
        seedCalendar()

        // the daily-image plugin from the repo, so the Today picture shows a plugin card (needs the network)
        let plugin = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../plugins/daily-image.sh").standardizedFileURL
        if FileManager.default.fileExists(atPath: plugin.path) {
            try? FileManager.default.createDirectory(at: AppPaths.plugins, withIntermediateDirectories: true)
            try? FileManager.default.copyItem(at: plugin, to: AppPaths.plugins.appendingPathComponent("daily-image.sh"))
            Plugins.shared.start([.init(name: "daily-image")])
            for _ in 0..<150 where Plugins.shared.cards["daily-image"] == nil && Plugins.shared.errors["daily-image"] == nil {
                try? await Task.sleep(for: .milliseconds(200))
            }
        }

        await shoot(windowed(MainView(initialTab: 1)), "matrix", to: out)
        await shoot(windowed(MainView(initialTab: 0)), "today", to: out)
        await shoot(windowed(MainView(initialTab: 2)), "calendar", to: out)
        seedPlan(store)
        if let it = store.todayItems.first {
            await shoot(windowed(TaskDetail(item: it)), "detail", to: out)
        }
        store.startFocus()
        FocusPanel.shared.hide()
        try? await Task.sleep(for: .seconds(3))
        await shoot(FocusView().padding(28).shadow(color: .black.opacity(0.25), radius: 12, y: 6), "focus", to: out)
        store.stopFocus()
        // the tomato's five moods, for the README
        await shoot(HStack(spacing: 18) {
            ForEach(Tomato.Mood.allCases, id: \.self) { m in
                VStack(spacing: 4) {
                    Tomato(mood: m, animated: false).frame(width: 110, height: 110)
                    Text(m.help).font(.caption).foregroundStyle(.secondary)
                }
            }
        }.padding(20).background(Color(white: 0.97)), "tomato", to: out)
        // the repository's social preview (GitHub: 1280 x 640): the bear and the tomato, nothing else
        await shoot(ZStack(alignment: .bottom) {
            LinearGradient(colors: [Color(red: 0.98, green: 0.96, blue: 0.92), Color(red: 0.92, green: 0.89, blue: 0.84)],
                           startPoint: .top, endPoint: .bottom)
            HStack(alignment: .bottom, spacing: -18) {
                // the bear faces left: the tomato on the left, so he looks at it
                Tomato(mood: .focus, animated: false).frame(width: 136, height: 136).offset(y: -3)
                PalFigure(bow: 0, tall: 1).scaleEffect(1.12, anchor: .bottom)
            }
            .padding(.bottom, 26)
        }.frame(width: 640, height: 320), "social", to: out)
    }

    /// A few blocks on the Day tab: two Today tasks and lunch, around the made-up events.
    private static func seedPlan(_ store: Store) {
        let cal = Calendar.current
        func at(_ h: Int, _ m: Int) -> Date { cal.date(bySettingHour: h, minute: m, second: 0, of: Date())! }
        let today = store.todayItems
        if today.count > 1 {
            store.addBlock(key: today[0].id, title: today[0].title, start: at(9, 0), minutes: 45)
            store.addBlock(key: today[1].id, title: today[1].title, start: at(14, 0), minutes: 90)
        }
        store.addBlock(key: nil, title: "Lunch", start: at(12, 30), minutes: 45)
    }

    private static func seedTasks(_ store: Store) {
        let b = LocalSource.boardID
        let tasks: [(String, String, Bool, String?)] = [
            ("Send the signed contract to Northwind", "do", true, "Legal approved the last version on Friday. Scan, sign, send to Dana."),
            ("Fix the login bug support reported", "do", true, nil),
            ("Prepare the slides for Thursday's review", "do", false, nil),
            ("Plan the Q1 roadmap with the team", "schedule", true, "Book two hours, invite product and design."),
            ("Write the decision note on caching", "schedule", false, nil),
            ("Book the yearly health check", "schedule", false, nil),
            ("Read chapter 3 of the onboarding guide", "schedule", false, nil),
            ("Order new office chairs", "delegate", false, nil),
            ("Collect the expense receipts for November", "delegate", true, nil),
            ("Answer the newsletter survey", "delegate", false, nil),
            ("Tidy up the bookmarks folder", "delete", false, nil),
            ("Watch the recorded webinar on spreadsheets", "delete", false, nil),
        ]
        for (text, q, today, _) in tasks { store.add(text: text, quadrant: q, boardID: b, toToday: today) }
        for (text, _, _, notes) in tasks where notes != nil {
            if let it = store.items[b]?.first(where: { $0.raw == text }) { store.edit(it, text: text, notes: notes) }
        }
        let day = Calendar.current.startOfDay(for: Date())
        func at(_ h: Double) -> Date { day.addingTimeInterval(h * 3600) }
        let today = store.todayItems
        if today.count > 1 {
            store.data.log = [
                .init(key: today[0].id, title: today[0].title, start: at(9.2), seconds: 1500),
                .init(key: today[1].id, title: today[1].title, start: at(10.1), seconds: 1500),
                .init(key: today[1].id, title: today[1].title, start: at(11.0), seconds: 1080),
            ]
        }
        store.data.completed = [
            .init(key: "\(b)|demo-1", title: "Reply to Sam about the offsite", start: at(8.9), seconds: 600),
            .init(key: "\(b)|demo-2", title: "Renew the domain name", start: at(11.4), seconds: 0),
        ]
        store.data.pomodoros = [at(9.6), at(10.5), at(11.3)]
    }

    /// Also used live with FOCUSBOARD_DEMO_CALENDAR=1, for screen recordings without your real events.
    static func seedCalendar() {
        let day = Calendar.current.startOfDay(for: Date())
        func at(_ d: Int, _ h: Double) -> Date { day.addingTimeInterval(Double(d) * 86400 + h * 3600) }
        let work = NSColor.systemBlue, home = NSColor.systemGreen, family = NSColor.systemOrange
        CalendarModel.shared.showDemo(now: at(0, 13.67), events: [
            ("Work", work, "Daily stand-up", at(0, 9), at(0, 9.25), false, nil),
            ("Work", work, "Design review: new onboarding", at(0, 10.5), at(0, 11.5), false, "Room 4.12"),
            ("Home", home, "Lunch with Sam", at(0, 12.5), at(0, 13.25), false, "Corner café"),
            ("Work", work, "Customer call: Northwind", at(0, 14), at(0, 15), false, "Video call"),
            ("Work", work, "1:1 with Maria", at(0, 16.5), at(0, 17), false, nil),
            ("Family", family, "Pick up the kids", at(0, 17.5), at(0, 18), false, nil),
            ("Work", work, "Sprint planning", at(1, 10), at(1, 12), false, nil),
            ("Home", home, "Dentist", at(1, 17.5), at(1, 18), false, nil),
            ("Work", work, "Team offsite", at(2, 0), at(3, 0), true, nil),
            ("Work", work, "Quarterly review", at(3, 14), at(3, 16), false, nil),
            ("Family", family, "Birthday dinner", at(4, 19), at(4, 21.5), false, nil),
            ("Home", home, "Running club", at(5, 9), at(5, 10), false, nil),
            ("Work", work, "Daily stand-up", at(6, 9), at(6, 9.25), false, nil),
        ])
    }

    /// A solid window background, rounded corners, a hairline border and a soft shadow, on a transparent
    /// margin: the picture reads as a window on light and dark pages alike.
    private static func windowed<V: View>(_ view: V) -> some View {
        view
            .background(Color(nsColor: .windowBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(.black.opacity(0.18), lineWidth: 1))
            .padding(28)
            .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
    }

    /// Show the view in a borderless light-mode window, let it lay out, save it at screen scale.
    private static func shoot<V: View>(_ view: V, _ name: String, to out: URL) async {
        let host = NSHostingView(rootView: view.environmentObject(Store.shared))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let w = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.appearance = NSAppearance(named: .aqua)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.contentView = host
        w.center()
        w.orderFrontRegardless()
        try? await Task.sleep(for: .seconds(1.5))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        w.setContentSize(host.fittingSize)
        try? await Task.sleep(for: .seconds(0.5))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        let url = out.appendingPathComponent("\(name).png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("wrote \(url.path)")
        w.orderOut(nil)
    }
}
