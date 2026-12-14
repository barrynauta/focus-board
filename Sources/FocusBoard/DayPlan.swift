import EventKit
import SwiftUI

/// The Today tab (Today and the Day plan in one since 14 Dec 2026): plan the day on a timeline, a bit like
/// Structured. On top the Today tasks that have no time yet; drag one onto the timeline, or click + for the
/// next free slot. Drag a block to
/// move it, drag its lower edge to change its length, click an empty spot for an own block (lunch,
/// gym). Calendar events of macOS Calendar stand in their own lane, read only. Blocks are kept in
/// the app data file (Sidecar.plan); nothing is written to Calendar.
struct DayPlanView: View {
    @EnvironmentObject var store: Store
    @Binding var tab: Int
    @ObservedObject private var calendar = CalendarModel.shared
    @State private var dayOffset = 0
    @State private var newBlockAt: NewBlock?

    struct NewBlock: Identifiable {
        let id = UUID()
        var start: Date
        var block: PlanBlock?   // set when renaming an existing own block
    }

    private var day: Date {
        Calendar.current.date(byAdding: .day, value: dayOffset, to: Calendar.current.startOfDay(for: Date()))!
    }

    var body: some View {
        VStack(spacing: 6) {
            dayBar
            if dayOffset == 0 {
                Inbox(day: day, tab: $tab, nextFree: nextFreeSlot).padding(.horizontal, 12)
            }
            Timeline(day: day, events: events, allDay: allDayEvents) { start in
                newBlockAt = NewBlock(start: start)
            } onRename: { b in
                newBlockAt = NewBlock(start: b.start, block: b)
            }
            .padding(.horizontal, 12)
        }
        .padding(.bottom, 8)
        .onAppear { calendar.start() }
        .sheet(item: $newBlockAt) { nb in
            OwnBlockSheet(start: nb.start, block: nb.block).environmentObject(store)
        }
    }

    private var dayBar: some View {
        HStack(spacing: 8) {
            Button { dayOffset -= 1 } label: { Image(systemName: "chevron.left") }
                .buttonStyle(.borderless).disabled(dayOffset <= 0)
            Text(dayLabel).font(.subheadline.weight(.semibold)).frame(minWidth: 150)
            Button { dayOffset += 1 } label: { Image(systemName: "chevron.right") }
                .buttonStyle(.borderless).disabled(dayOffset >= calendar.upcomingDays)
            if dayOffset != 0 { Button("Today") { dayOffset = 0 }.controlSize(.small) }
            Spacer()
            Text(summary).font(.caption).foregroundStyle(.secondary)
            DoneTodayMenu()
            if calendar.access == .granted { CalendarsMenu() }
        }
        .padding(.horizontal, 12)
    }

    private var dayLabel: String {
        let f = DateFormatter(); f.dateFormat = "EEE d MMM"
        let s = f.string(from: day)
        return dayOffset == 0 ? "Today, \(s)" : dayOffset == 1 ? "Tomorrow, \(s)" : s
    }

    // MARK: events and free time

    private var dayEvents: [EKEvent] {
        if dayOffset == 0 { return calendar.today }
        return calendar.upcoming.first { Calendar.current.isDate($0.day, inSameDayAs: day) }?.events ?? []
    }
    private var events: [EKEvent] { dayEvents.filter { !$0.isAllDay } }
    private var allDayEvents: [EKEvent] { dayEvents.filter(\.isAllDay) }

    /// Busy spans of the day: events and planned blocks that are not done.
    private var busy: [(Date, Date)] {
        (events.map { ($0.startDate!, $0.endDate!) } + store.plan(on: day).filter { $0.done != true }.map { ($0.start, $0.end) })
            .sorted { $0.0 < $1.0 }
    }

    private func at(_ hour: Int) -> Date { Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day)! }

    /// Free minutes between now (or 09:00) and 18:00.
    private var freeMinutes: Int {
        var from = max(at(9), dayOffset == 0 ? Date() : at(9))
        let until = at(18)
        guard from < until else { return 0 }
        var free = 0.0
        for (s, e) in busy where e > from {
            if s >= until { break }
            if s > from { free += s.timeIntervalSince(from) }
            from = max(from, e)
            if from >= until { break }
        }
        if from < until { free += until.timeIntervalSince(from) }
        return Int(free / 60)
    }

    /// The first free 30 minutes from now (rounded up to a quarter) or from 09:00, before midnight.
    private func nextFreeSlot(_ minutes: Int) -> Date {
        let cal = Calendar.current
        var t = dayOffset == 0 ? max(Date(), at(Timeline.firstHour)) : at(9)
        let q = cal.component(.minute, from: t) % 15
        if q != 0 || cal.component(.second, from: t) > 0 {
            t = cal.date(byAdding: .minute, value: 15 - q, to: cal.date(bySetting: .second, value: 0, of: t)!)!
        }
        for (s, e) in busy {
            if e <= t { continue }
            if s.timeIntervalSince(t) >= Double(minutes) * 60 { break }
            t = max(t, e)
        }
        return t
    }

    private var summary: String {
        let blocks = store.plan(on: day)
        let planned = blocks.filter { $0.done != true }.reduce(0) { $0 + $1.minutes }
        var parts = ["\(blocks.count) block\(blocks.count == 1 ? "" : "s")"]
        if planned > 0 { parts.append("\(minutesText(planned)) planned") }
        parts.append("\(minutesText(freeMinutes)) free before 18:00")
        return parts.joined(separator: ", ")
    }
}

// MARK: - Inbox

private struct Inbox: View {
    @EnvironmentObject var store: Store
    let day: Date
    @Binding var tab: Int
    let nextFree: (Int) -> Date

    var body: some View {
        let items = store.unplanned(on: day)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("To plan (\(items.count))").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text("drag onto the timeline, + for the next free half hour, right-click to delay")
                    .font(.caption2).foregroundStyle(.tertiary)
                Spacer()
                if !store.missingToday.isEmpty {
                    Button("Clear \(store.missingToday.count) done elsewhere") { store.clearMissing() }
                        .buttonStyle(.link).font(.caption2)
                }
            }
            if items.isEmpty {
                HStack(spacing: 6) {
                    Text(store.todayItems.isEmpty ? "Nothing on Today yet." : "Every Today task has a time.")
                        .font(.caption).foregroundStyle(.tertiary)
                    if store.todayItems.isEmpty { Button("Pick from the matrix") { tab = 1 }.controlSize(.small) }
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(items) { it in InboxChip(item: it, nextFree: nextFree) }
                    }
                }
            }
        }
    }
}

/// One Today task without a time: drag it onto the timeline, + for the next free half hour,
/// circle to tick it off, right-click to plan, delay or take it off Today.
private struct InboxChip: View {
    @EnvironmentObject var store: Store
    let item: TodoItem
    let nextFree: (Int) -> Date
    @State private var schedule = false
    @State private var detail = false

    var body: some View {
        let color = store.quadrant(item.quadrant).swiftColor
        HStack(spacing: 5) {
            Button { store.complete(item) } label: { Image(systemName: "circle").foregroundStyle(color) }
                .buttonStyle(.borderless).help("Done: tick it off on the board")
            Text(item.title).font(.callout).lineLimit(2).frame(maxWidth: 190, alignment: .leading)
                .onTapGesture { detail = true }
            Button {
                store.addBlock(key: item.id, title: item.title, start: nextFree(30), minutes: 30)
            } label: { Image(systemName: "plus.circle") }
                .buttonStyle(.borderless).help("Plan 30 minutes at the next free time")
        }
        .padding(.horizontal, 6).padding(.vertical, 4)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
        .overlay(alignment: .leading) { RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 3) }
        .draggable(item.id) {
            Text(item.title).padding(6).background(color.opacity(0.3), in: RoundedRectangle(cornerRadius: 6))
        }
        .contextMenu {
            Button("Plan a time or delay...") { schedule = true }
            DelayMenu(item: item)
            Button("Take off Today") { store.removeFromToday(item.id) }
            Button("Details...") { detail = true }
        }
        .popover(isPresented: $schedule, arrowEdge: .bottom) { ScheduleSheet(item: item).environmentObject(store) }
        .popover(isPresented: $detail, arrowEdge: .bottom) { TaskDetail(item: item).environmentObject(store) }
    }
}

/// Quick delays for a right-click menu: off Today, new due date on the board line, stays in the matrix.
struct DelayMenu: View {
    @EnvironmentObject var store: Store
    let item: TodoItem

    var body: some View {
        Menu("Delay") {
            Button("Tomorrow") { store.delay(item, to: offset(1)) }
            Button("Day after tomorrow") { store.delay(item, to: offset(2)) }
            Button("Next week (Monday)") { store.delay(item, to: nextMonday) }
            Button("In two weeks") { store.delay(item, to: offset(14)) }
        }
    }

    private func offset(_ d: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: d, to: Calendar.current.startOfDay(for: Date()))!
    }
    private var nextMonday: Date {
        let cal = Calendar.current
        return cal.nextDate(after: cal.startOfDay(for: Date()), matching: DateComponents(weekday: 2), matchingPolicy: .nextTime)!
    }
}

/// "Done today (n)" in the day bar: what was ticked off today, click one to undo it.
private struct DoneTodayMenu: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let done = store.completedToday
        if !done.isEmpty {
            Menu("Done (\(done.count))") {
                ForEach(done.reversed(), id: \.start) { e in
                    Button("Undo: \(e.title)") { store.uncomplete(e) }
                }
            }
            .menuStyle(.borderlessButton).fixedSize().font(.caption)
            .help("Ticked off today; pick one to undo")
        }
    }
}

// MARK: - Timeline

private struct Timeline: View {
    @EnvironmentObject var store: Store
    let day: Date
    let events: [EKEvent]
    let allDay: [EKEvent]
    let onEmptyClick: (Date) -> Void
    let onRename: (PlanBlock) -> Void

    static let firstHour = 6
    static let lastHour = 24
    static let hourHeight: CGFloat = 56
    static let labelWidth: CGFloat = 40
    static let top: CGFloat = 10   // room for the first hour label
    private var height: CGFloat { CGFloat(Self.lastHour - Self.firstHour) * Self.hourHeight + Self.top + 6 }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !allDay.isEmpty {
                HStack(spacing: 4) {
                    ForEach(allDay, id: \.eventIdentifier) { e in
                        Text(e.title ?? "").font(.caption2).lineLimit(1).padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color(nsColor: e.calendar.color).opacity(0.2), in: Capsule())
                    }
                }
                .padding(.leading, Self.labelWidth)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    GeometryReader { geo in
                        content(width: geo.size.width)
                    }
                    .frame(height: height)
                }
                .onAppear { scrollToNow(proxy) }
                .onChange(of: day) { scrollToNow(proxy) }
            }
            .background(Color(nsColor: .textBackgroundColor).opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func scrollToNow(_ proxy: ScrollViewProxy) {
        let isToday = Calendar.current.isDateInToday(day)
        let h = isToday ? Calendar.current.component(.hour, from: Date()) - 1 : 8
        proxy.scrollTo(min(max(h, Self.firstHour), Self.lastHour - 1), anchor: .top)
    }

    @ViewBuilder private func content(width: CGFloat) -> some View {
        let lane = width - Self.labelWidth - 6
        let eventW = events.isEmpty ? 0 : lane * 0.38
        let blockX = Self.labelWidth + (events.isEmpty ? 0 : eventW + 4)
        let blockW = lane - (events.isEmpty ? 0 : eventW + 4)
        let blocks = store.plan(on: day)
        ZStack(alignment: .topLeading) {
            // hour grid; a click on an empty spot makes an own block there
            Color.clear.contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { p in onEmptyClick(date(atY: p.y)) }
            ForEach(Self.firstHour..<Self.lastHour, id: \.self) { h in
                HStack(alignment: .top, spacing: 4) {
                    Text(String(format: "%02d:00", h)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: Self.labelWidth - 4, alignment: .trailing)
                    Rectangle().fill(.secondary.opacity(0.2)).frame(height: 1).padding(.top, 6)
                }
                .offset(y: Self.top + CGFloat(h - Self.firstHour) * Self.hourHeight - 6)
                .id(h)
                .allowsHitTesting(false)
            }
            ForEach(events, id: \.eventIdentifier) { e in
                EventBlock(event: e)
                    .frame(width: eventW, height: max(16, y(of: e.endDate) - y(of: e.startDate) - 2), alignment: .top)
                    .clipped()
                    .offset(x: Self.labelWidth, y: y(of: e.startDate) + 1)
            }
            ForEach(Array(blocks.enumerated()), id: \.element.id) { idx, b in
                // a block that overlaps an earlier one shifts right a little, so both stay visible
                let shift = CGFloat(blocks[..<idx].filter { $0.end > b.start }.count) * 14
                BlockView(block: b, onRename: onRename)
                    .frame(width: max(60, blockW - shift), height: max(18, CGFloat(b.minutes) / 60 * Self.hourHeight - 2), alignment: .top)
                    .offset(x: blockX + shift, y: y(of: b.start) + 1)
            }
            if Calendar.current.isDateInToday(day) {
                TimelineView(.periodic(from: .now, by: 30)) { tl in
                    HStack(spacing: 0) {
                        Circle().fill(.red).frame(width: 7, height: 7)
                        Rectangle().fill(.red).frame(height: 1.5)
                    }
                    .frame(width: lane + 4)
                    .offset(x: Self.labelWidth - 4, y: y(of: tl.date) - 3.5)
                    .allowsHitTesting(false)
                }
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .dropDestination(for: String.self) { keys, p in
            guard let key = keys.first, let it = store.item(key) else { return false }
            store.addBlock(key: key, title: it.title, start: date(atY: p.y), minutes: 30)
            return true
        }
    }

    private func y(of d: Date) -> CGFloat {
        let m = d.timeIntervalSince(Calendar.current.date(bySettingHour: Self.firstHour, minute: 0, second: 0, of: day)!) / 60
        return Self.top + CGFloat(m) / 60 * Self.hourHeight
    }

    /// The quarter hour at a height, never before the first hour or after 23:45.
    private func date(atY y: CGFloat) -> Date {
        let quarters = Int(((y - Self.top) / Self.hourHeight * 4).rounded(.down))
        let q = min(max(quarters, 0), (Self.lastHour - Self.firstHour) * 4 - 1)
        let base = Calendar.current.date(bySettingHour: Self.firstHour, minute: 0, second: 0, of: day)!
        return base.addingTimeInterval(Double(q) * 15 * 60)
    }
}

private struct EventBlock: View {
    let event: EKEvent
    @State private var showDetail = false

    var body: some View {
        let c = Color(nsColor: event.calendar.color)
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title ?? "").font(.caption).lineLimit(2)
                Text(range(event.startDate, event.endDate)).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(c.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
        .onTapGesture { if !openInCalendar(event) { showDetail = true } }
        .contextMenu {
            Button("Open in Calendar") { _ = openInCalendar(event) }
            Button("Details") { showDetail = true }
        }
        .popover(isPresented: $showDetail, arrowEdge: .leading) { EventDetail(event: event) }
        .help("From your calendar, read only: click to open in Calendar, right-click for details")
    }
}

/// A planned block: move it by dragging, change its length with the handle at the bottom.
private struct BlockView: View {
    @EnvironmentObject var store: Store
    let block: PlanBlock
    let onRename: (PlanBlock) -> Void
    @State private var moveY: CGFloat = 0
    @State private var resizeY: CGFloat = 0
    @State private var showDetail = false
    @State private var showSchedule = false

    private static let quarter = Timeline.hourHeight / 4

    var body: some View {
        let item = block.key.flatMap { store.item($0) }
        let color = item.map { store.quadrant($0.quadrant).swiftColor } ?? .teal
        let done = block.done == true
        let now = Date()
        let current = !done && block.start <= now && now < block.end
        let shownStart = block.start.addingTimeInterval(Double(snap(moveY)) * 15 * 60)
        let shownMinutes = max(15, block.minutes + snap(resizeY) * 15)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 5) {
                Button { store.toggleBlockDone(block) } label: {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(color)
                }
                .buttonStyle(.borderless)
                .help(block.key == nil ? "Done (click again to undo)" : "Done: tick the task off on the board")
                VStack(alignment: .leading, spacing: 1) {
                    Text(block.title).font(.callout.weight(current ? .semibold : .regular)).lineLimit(2)
                        .strikethrough(done, color: .secondary)
                    Text("\(range(shownStart, shownStart.addingTimeInterval(Double(shownMinutes) * 60))), \(minutesText(shownMinutes))")
                        .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6).padding(.top, 3)
            Spacer(minLength: 0)
            // resize handle
            Capsule().fill(color.opacity(0.5)).frame(width: 24, height: 3)
                .frame(maxWidth: .infinity).frame(height: 7)
                .contentShape(Rectangle())
                .onHover { inside in if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() } }
                .gesture(DragGesture(minimumDistance: 1)
                    .onChanged { resizeY = $0.translation.height }
                    .onEnded { v in
                        store.updateBlock(block.id, minutes: block.minutes + snap(v.translation.height) * 15)
                        resizeY = 0
                    })
        }
        .frame(height: max(18, CGFloat(shownMinutes) / 60 * Timeline.hourHeight - 2), alignment: .top)
        .background(color.opacity(done ? 0.07 : 0.2), in: RoundedRectangle(cornerRadius: 6))
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(color.opacity(done ? 0.4 : 1)).frame(width: 4)
        }
        .overlay {
            if current { RoundedRectangle(cornerRadius: 6).stroke(color, lineWidth: 2) }
        }
        .opacity(done ? 0.6 : 1)
        .offset(y: CGFloat(snap(moveY)) * Self.quarter)
        .gesture(DragGesture(minimumDistance: 4)
            .onChanged { moveY = $0.translation.height }
            .onEnded { v in
                let start = block.start.addingTimeInterval(Double(snap(v.translation.height)) * 15 * 60)
                store.updateBlock(block.id, start: start)
                moveY = 0
            })
        .onTapGesture(count: 2) { if item != nil { showDetail = true } else { onRename(block) } }
        .popover(isPresented: $showDetail, arrowEdge: .trailing) {
            if let item { TaskDetail(item: item).environmentObject(store) }
        }
        .popover(isPresented: $showSchedule, arrowEdge: .trailing) {
            if let item { ScheduleSheet(item: item, block: block).environmentObject(store) }
        }
        .contextMenu {
            Menu("Length") {
                ForEach([15, 30, 45, 60, 90, 120, 180], id: \.self) { m in
                    Button(minutesText(m)) { store.updateBlock(block.id, minutes: m) }
                }
            }
            if let key = block.key, item != nil, store.config.pomodoro {
                Button("Focus on this now") { store.focus(on: key) }
            }
            if block.key == nil { Button("Rename...") { onRename(block) } }
            if let item, !done {
                Button("Reschedule or delay...") { showSchedule = true }
                DelayMenu(item: item)
            }
            if item != nil { Button("Details...") { showDetail = true } }
            Divider()
            Button("Remove from the plan") { store.removeBlock(block.id) }
        }
        .help("Drag to move, drag the bottom edge to change the length, right-click for more")
    }

    private func snap(_ dy: CGFloat) -> Int { Int((dy / Self.quarter).rounded()) }
}

/// A new own block (lunch, gym, a call), or renaming one.
private struct OwnBlockSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let start: Date
    let block: PlanBlock?
    @State private var title = ""
    @State private var minutes = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(block == nil ? "New block at \(timeOf(start))" : "Rename block").font(.headline)
            TextField("What, for example Lunch", text: $title).textFieldStyle(.roundedBorder).frame(width: 260)
                .onSubmit(save)
            if block == nil {
                Picker("Length", selection: $minutes) {
                    ForEach([15, 30, 45, 60, 90, 120, 180], id: \.self) { Text(minutesText($0)).tag($0) }
                }
                .frame(width: 200)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(block == nil ? "Add" : "Save", action: save).keyboardShortcut(.defaultAction)
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(16)
        .onAppear { title = block?.title ?? "" }
    }

    private func save() {
        let t = title.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        if let block { store.updateBlock(block.id, title: t) } else {
            store.addBlock(key: nil, title: t, start: start, minutes: minutes)
        }
        dismiss()
    }
}

// MARK: - small helpers

private func timeOf(_ d: Date) -> String {
    let f = DateFormatter(); f.dateFormat = "HH:mm"; return f.string(from: d)
}
private func range(_ a: Date, _ b: Date) -> String { "\(timeOf(a)) to \(timeOf(b))" }
func minutesText(_ m: Int) -> String {
    m < 60 ? "\(m) min" : m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60)"
}
