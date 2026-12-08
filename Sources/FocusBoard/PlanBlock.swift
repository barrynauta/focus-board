import Foundation

/// One block on the Day tab: a Today task (key set) or an own block such as lunch (key nil).
struct PlanBlock: Codable, Identifiable, Hashable {
    var id = UUID()
    var key: String?      // TodoItem.id, nil for an own block
    var title: String     // kept, so a block still reads well after its task is ticked off
    var start: Date
    var minutes: Int
    var done: Bool? = nil

    var end: Date { start.addingTimeInterval(Double(minutes) * 60) }
}
