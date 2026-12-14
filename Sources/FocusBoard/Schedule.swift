import SwiftUI

/// Plan, delay or reschedule one task (14 Dec 2026). Opened from the sun button in the matrix, from a task
/// on Today's "to plan" row, and from a block on the timeline. Every choice writes to the same data:
/// Today, the plan blocks and, for another day, the due date on the task's board line.
struct ScheduleSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    let item: TodoItem
    var block: PlanBlock? = nil
    @State private var day = Date()
    @State private var time = Date()
    @State private var minutes = 30

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.title).font(.headline).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            if block == nil {
                if store.isToday(item) {
                    Button("Take off Today") { store.removeFromToday(item.id); dismiss() }
                } else {
                    Button("Today, no time yet") { store.plan(item, start: nil); dismiss() }
                        .keyboardShortcut(.defaultAction)
                }
                Divider()
            }
            Text(block == nil ? "At a time" : "Move to").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            HStack {
                DatePicker("", selection: $day, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                    .labelsHidden()
                DatePicker("", selection: $time, displayedComponents: .hourAndMinute).labelsHidden()
                Picker("", selection: $minutes) {
                    ForEach([15, 30, 45, 60, 90, 120, 180], id: \.self) { Text(minutesText($0)).tag($0) }
                }
                .labelsHidden().frame(width: 80)
            }
            Button(block == nil ? "Plan" : "Move") {
                let start = combined
                if let block {
                    store.reschedule(block, to: start)
                    store.updateBlock(block.id, minutes: minutes)
                } else {
                    store.plan(item, start: start, minutes: minutes)
                }
                dismiss()
            }
            Divider()
            Text("Not now: stays in the matrix with a new date").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            HStack {
                Button("Tomorrow") { delay(by: 1) }
                Button("Next week") { delay(to: nextMonday) }
                Button("To \(dayLabel(day))") { delay(to: day) }
                    .disabled(Calendar.current.isDateInToday(day))
            }
        }
        .controlSize(.small)
        .padding(14)
        .frame(width: 340)
        .onAppear {
            if let block { day = block.start; time = block.start; minutes = block.minutes } else { time = nextQuarter() }
        }
    }

    private var combined: Date {
        let cal = Calendar.current
        let t = cal.dateComponents([.hour, .minute], from: time)
        return cal.date(bySettingHour: t.hour ?? 9, minute: t.minute ?? 0, second: 0, of: day) ?? day
    }

    private var nextMonday: Date {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return cal.nextDate(after: today, matching: DateComponents(weekday: 2), matchingPolicy: .nextTime) ?? today
    }

    private func delay(by days: Int) {
        let cal = Calendar.current
        delay(to: cal.date(byAdding: .day, value: days, to: cal.startOfDay(for: Date()))!)
    }

    private func delay(to d: Date) {
        store.delay(item, to: Calendar.current.startOfDay(for: d))
        dismiss()
    }

    private func nextQuarter() -> Date {
        let cal = Calendar.current
        let now = Date()
        let m = cal.component(.minute, from: now)
        let base = cal.date(bySettingHour: cal.component(.hour, from: now), minute: 0, second: 0, of: now)!
        return base.addingTimeInterval(Double((m / 15 + 1) * 15) * 60)
    }

    private func dayLabel(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "EEE d MMM"; return f.string(from: d)
    }
}

/// The sun button in the matrix: opens the schedule sheet instead of a plain toggle.
struct ScheduleButton: View {
    @EnvironmentObject var store: Store
    let item: TodoItem
    @State private var open = false

    var body: some View {
        let planned = store.data.plan.contains { $0.key == item.id && $0.done != true && $0.start >= Calendar.current.startOfDay(for: Date()) }
        Button { open = true } label: {
            Image(systemName: store.isToday(item) ? "sun.max.fill" : planned ? "calendar" : "sun.max")
                .foregroundStyle(store.isToday(item) || planned ? Color.orange : Color.secondary)
        }
        .buttonStyle(.borderless)
        .help(store.isToday(item) ? "On Today: click to plan a time, delay or take it off" : "Plan: Today, a time, or later")
        .popover(isPresented: $open, arrowEdge: .trailing) { ScheduleSheet(item: item).environmentObject(store) }
    }
}
