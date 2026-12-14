import EventKit
import SwiftUI

/// Calendar events from macOS Calendar (EventKit): every account added there (iCloud, Google,
/// Exchange, ...). Read only. Calendars can be hidden in the tab's menu; the choice is kept in
/// UserDefaults ("hiddenCalendars").
@MainActor
final class CalendarModel: ObservableObject {
    static let shared = CalendarModel()

    enum Access { case unknown, granted, denied }

    @Published private(set) var access: Access = .unknown
    @Published private(set) var today: [EKEvent] = []
    @Published private(set) var upcoming: [(day: Date, events: [EKEvent])] = []
    @Published private(set) var calendars: [EKCalendar] = []
    @Published var hidden: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "hiddenCalendars") ?? []) {
        didSet { UserDefaults.standard.set(Array(hidden), forKey: "hiddenCalendars"); reload() }
    }
    let upcomingDays = 7
    /// Set by showDemo (screenshots): fixed events and a fixed "now"; the real calendars are not read.
    @Published private(set) var demoNow: Date?

    private let store = EKEventStore()
    private var observer: NSObjectProtocol?
    private var timer: Timer?

    private init() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.reload() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.reload() }
        }
    }

    func start() {
        guard demoNow == nil else { return }
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess:
            access = .granted
            reload()
        case .notDetermined:
            store.requestFullAccessToEvents { granted, _ in
                Task { @MainActor in
                    self.access = granted ? .granted : .denied
                    if granted { self.reload() }
                }
            }
        default:
            access = .denied
        }
    }

    func reload() {
        guard access == .granted, demoNow == nil else { return }
        calendars = store.calendars(for: .event).sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        let shown = calendars.filter { !hidden.contains($0.calendarIdentifier) }
        guard !shown.isEmpty else { today = []; upcoming = []; return }
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date())
        let tomorrow = cal.date(byAdding: .day, value: 1, to: start)!
        let end = cal.date(byAdding: .day, value: upcomingDays + 1, to: start)!
        let all = store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: shown))
            .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
        today = all.filter { $0.startDate < tomorrow && $0.endDate > start }
        var days: [(Date, [EKEvent])] = []
        for d in 1...upcomingDays {
            let ds = cal.date(byAdding: .day, value: d, to: start)!
            let de = cal.date(byAdding: .day, value: 1, to: ds)!
            // an all-day or multi-day event shows on each day it covers
            let evs = all.filter { $0.startDate < de && $0.endDate > ds }
            if !evs.isEmpty { days.append((ds, evs)) }
        }
        upcoming = days.map { (day: $0.0, events: $0.1) }
    }

    /// Made-up calendars and events, for screenshots. Nothing is saved to Calendar.
    func showDemo(now: Date, events: [(calendar: String, color: NSColor, title: String, start: Date, end: Date, allDay: Bool, location: String?)]) {
        var cals: [String: EKCalendar] = [:]
        func cal(_ name: String, _ color: NSColor) -> EKCalendar {
            if let c = cals[name] { return c }
            let c = EKCalendar(for: .event, eventStore: store)
            c.title = name; c.cgColor = color.cgColor
            cals[name] = c
            return c
        }
        let all: [EKEvent] = events.map { d in
            let e = EKEvent(eventStore: store)
            e.title = d.title; e.startDate = d.start; e.endDate = d.end; e.isAllDay = d.allDay
            e.location = d.location; e.calendar = cal(d.calendar, d.color)
            return e
        }.sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
        demoNow = now
        access = .granted
        calendars = Array(cals.values)
        let c = Calendar.current
        let start = c.startOfDay(for: now), tomorrow = c.date(byAdding: .day, value: 1, to: start)!
        today = all.filter { $0.startDate < tomorrow && $0.endDate > start }
        upcoming = (1...upcomingDays).compactMap { d in
            let ds = c.date(byAdding: .day, value: d, to: start)!, de = c.date(byAdding: .day, value: 1, to: ds)!
            let evs = all.filter { $0.startDate < de && $0.endDate > ds }
            return evs.isEmpty ? nil : (day: ds, events: evs)
        }
    }

    func toggle(_ c: EKCalendar) {
        if hidden.contains(c.calendarIdentifier) { hidden.remove(c.calendarIdentifier) } else { hidden.insert(c.calendarIdentifier) }
    }
}

struct CalendarTab: View {
    @ObservedObject var model = CalendarModel.shared

    var body: some View {
        Group {
            switch model.access {
            case .granted:
                VStack(spacing: 6) {
                    HStack {
                        Spacer()
                        CalendarsMenu()
                        Button { model.reload() } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(.borderless).help("Re-read the calendars")
                    }
                    .padding(.horizontal, 12)
                    HStack(alignment: .top, spacing: 6) {
                        TodayColumn(events: model.today, fixedNow: model.demoNow)
                        UpcomingColumn(days: model.upcoming, count: model.upcomingDays)
                    }
                    .padding(.horizontal, 12)
                }
                .padding(.bottom, 8)
            case .denied:
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "calendar.badge.exclamationmark").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Focus Board has no access to your calendars.").foregroundStyle(.secondary)
                    Button("Open Privacy settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                    }
                    Text("Allow Focus Board under Calendars, then reopen this tab.").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            case .unknown:
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { model.start() }
    }
}

/// Which calendars to show, in the Calendar and Day tabs. macOS does not tell other apps which
/// calendars are switched off in the Calendar app, so Focus Board keeps its own list.
struct CalendarsMenu: View {
    @ObservedObject var model = CalendarModel.shared

    var body: some View {
        Menu {
            ForEach(model.calendars, id: \.calendarIdentifier) { c in
                Toggle(isOn: Binding(get: { !model.hidden.contains(c.calendarIdentifier) },
                                     set: { _ in model.toggle(c) })) {
                    Text("\(c.title)  (\(c.source.title))")
                }
            }
        } label: { Label("Calendars", systemImage: "calendar") }
        .menuStyle(.borderlessButton).fixedSize()
        .help("Choose the calendars Focus Board shows (switching one off in the Calendar app does not reach other apps)")
    }
}

private struct ColumnBox<Content: View>: View {
    let title: String
    let subtitle: String
    let color: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(subtitle).font(.caption2).foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(color.opacity(0.18))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) { content }
                    .padding(.horizontal, 6).padding(.vertical, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(color.opacity(0.4)))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

private struct TodayColumn: View {
    let events: [EKEvent]
    var fixedNow: Date? = nil

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { tl in
            let ctx = (date: fixedNow ?? tl.date, ())
            ColumnBox(title: "Today", subtitle: dayTitle(ctx.date), color: .accentColor) {
                if events.isEmpty {
                    Text("Nothing in the calendar today").font(.caption).foregroundStyle(.tertiary).padding(.vertical, 6)
                }
                let firstUpcoming = events.firstIndex { !$0.isAllDay && $0.endDate > ctx.date }
                ForEach(Array(events.enumerated()), id: \.offset) { idx, e in
                    if idx == firstUpcoming, idx > 0, !e.isAllDay, e.startDate > ctx.date {
                        NowLine(date: ctx.date)
                    }
                    EventRow(event: e, now: ctx.date, showDay: false)
                    Divider().opacity(0.4)
                }
            }
        }
    }
}

private struct UpcomingColumn: View {
    let days: [(day: Date, events: [EKEvent])]
    let count: Int

    var body: some View {
        ColumnBox(title: "Upcoming", subtitle: "next \(count) days", color: .teal) {
            if days.isEmpty {
                Text("Nothing in the next \(count) days").font(.caption).foregroundStyle(.tertiary).padding(.vertical, 6)
            }
            ForEach(days, id: \.day) { d in
                Text(dayTitle(d.day)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    .padding(.top, 6).padding(.bottom, 2)
                ForEach(Array(d.events.enumerated()), id: \.offset) { _, e in
                    EventRow(event: e, now: Date(), showDay: false)
                }
            }
        }
    }
}

private struct NowLine: View {
    let date: Date
    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(.red).frame(width: 6, height: 6)
            Rectangle().fill(.red).frame(height: 1)
            Text(timeText(date)).font(.caption2).foregroundStyle(.red)
        }
        .padding(.vertical, 2)
    }
}

private struct EventRow: View {
    let event: EKEvent
    let now: Date
    let showDay: Bool
    @State private var showDetail = false
    @State private var hovering = false

    var body: some View {
        let past = !event.isAllDay && event.endDate <= now
        let current = !event.isAllDay && event.startDate <= now && event.endDate > now
        HStack(alignment: .top, spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(Color(cgColor: event.calendar.cgColor)).frame(width: 4).padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title ?? "(no title)")
                    .fontWeight(current ? .semibold : .regular)
                    .lineLimit(2)
                    .underline(hovering, color: .secondary)
                Text(timeRange(event)).font(.caption2).foregroundStyle(current ? Color.red : Color.secondary)
            }
            Spacer(minLength: 0)
        }
        .font(.callout)
        .opacity(past ? 0.45 : 1)
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture { if !openInCalendar(event) { showDetail = true } }
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Open in Calendar") { _ = openInCalendar(event) }
            Button("Details") { showDetail = true }
        }
        .popover(isPresented: $showDetail, arrowEdge: .trailing) { EventDetail(event: event) }
        .help("Click to open in Calendar, right-click for details")
    }
}

/// Everything about one calendar event, shown when it is clicked.
struct EventDetail: View {
    let event: EKEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(Color(cgColor: event.calendar.cgColor)).frame(width: 8, height: 8)
                Text("\(event.calendar.title) (\(event.calendar.source.title))").font(.caption).foregroundStyle(.secondary)
            }
            Text(event.title ?? "(no title)").font(.headline).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Label("\(dayTitle(event.startDate)), \(timeRange(event))", systemImage: "clock").font(.callout)
            if let loc = event.location, !loc.isEmpty {
                Label(loc, systemImage: "mappin.and.ellipse").font(.callout).textSelection(.enabled)
            }
            if let url = event.url {
                Link(destination: url) { Label(url.absoluteString, systemImage: "link").lineLimit(1) }.font(.callout)
            }
            if let org = event.organizer?.name {
                Label("Organiser: \(org)", systemImage: "person").font(.caption).foregroundStyle(.secondary)
            }
            if let att = event.attendees, !att.isEmpty {
                let names = att.compactMap { $0.name }.prefix(8).joined(separator: ", ")
                Label("\(att.count) attendees" + (names.isEmpty ? "" : ": \(names)" + (att.count > 8 ? ", ..." : "")),
                      systemImage: "person.2").font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let notes = event.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                Divider()
                ScrollView {
                    Text(notes).font(.caption).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 180)
            }
        }
        .padding(14)
        .frame(width: 380)
    }
}

/// Open an event in the Calendar app (14 Dec 2026): ical://ekevent/<id>, with the occurrence's start for a
/// repeating event. False when the event has no id (demo data), so the caller can show the details instead.
@discardableResult
func openInCalendar(_ e: EKEvent) -> Bool {
    guard e.eventIdentifier != nil else { return false }
    var path = e.calendarItemIdentifier
    if e.hasRecurrenceRules {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        path = f.string(from: e.startDate) + "/" + path
    }
    let id = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
    guard let url = URL(string: "ical://ekevent/\(id)?method=show&options=more") else { return false }
    return NSWorkspace.shared.open(url)
}

private func dayTitle(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_GB")
    f.dateFormat = Calendar.current.isDateInTomorrow(d) ? "'Tomorrow,' EEE d MMM" : "EEE d MMM"
    return f.string(from: d)
}

private func timeText(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_GB")
    f.dateFormat = "HH:mm"
    return f.string(from: d)
}

private func timeRange(_ e: EKEvent) -> String {
    if e.isAllDay { return "all day" }
    return "\(timeText(e.startDate)) to \(timeText(e.endDate))"
}
