import Foundation

enum Paths {
    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Nyativity", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

private func makeEncoder() -> JSONEncoder {
    let e = JSONEncoder()
    e.dateEncodingStrategy = .iso8601
    e.outputFormatting = [.prettyPrinted, .sortedKeys]
    return e
}

private func makeDecoder() -> JSONDecoder {
    let d = JSONDecoder()
    d.dateDecodingStrategy = .iso8601
    return d
}

final class GoalStore: ObservableObject {
    @Published var goals: [Goal] { didSet { save() } }
    private let url = Paths.directory.appendingPathComponent("goals.json")

    init() {
        if let data = try? Data(contentsOf: url),
           let saved = try? makeDecoder().decode([Goal].self, from: data), !saved.isEmpty {
            goals = saved
        } else {
            goals = Goal.defaults
        }
    }

    private func save() {
        if let data = try? makeEncoder().encode(goals) { try? data.write(to: url, options: .atomic) }
    }
}

final class SessionStore: ObservableObject {
    @Published private(set) var sessions: [SessionRecord] = []
    private let url = Paths.directory.appendingPathComponent("sessions.json")

    init() {
        if let data = try? Data(contentsOf: url),
           let saved = try? makeDecoder().decode([SessionRecord].self, from: data) {
            sessions = saved
        }
    }

    /// In-memory store for previews and rendering checks; never touches disk.
    init(preview: [SessionRecord]) { sessions = preview }

    func add(_ record: SessionRecord) {
        sessions.append(record)
        if let data = try? makeEncoder().encode(sessions) { try? data.write(to: url, options: .atomic) }
    }

    var today: [SessionRecord] {
        sessions.filter { Calendar.current.isDateInToday($0.start) }
    }
}

final class TodoStore: ObservableObject {
    @Published private(set) var items: [TodoItem] = []
    private let url = Paths.directory.appendingPathComponent("todos.json")

    init() {
        if let data = try? Data(contentsOf: url),
           let saved = try? makeDecoder().decode([TodoItem].self, from: data) {
            items = saved
        }
    }

    private func save() {
        if let data = try? makeEncoder().encode(items) { try? data.write(to: url, options: .atomic) }
    }

    func add(_ title: String, goalID: UUID?) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        items.append(TodoItem(title: t, goalID: goalID))
        save()
    }

    func toggle(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].done.toggle()
        items[i].doneAt = items[i].done ? Date() : nil
        save()
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    /// Open tasks: the selected goal's first, then the rest, oldest first.
    func open(preferring goalID: UUID?) -> [TodoItem] {
        items.filter { !$0.done }.sorted {
            let a = $0.goalID == goalID, b = $1.goalID == goalID
            return a != b ? a : $0.createdAt < $1.createdAt
        }
    }

    var doneToday: [TodoItem] {
        items.filter { $0.done && ($0.doneAt.map { Calendar.current.isDateInToday($0) } ?? false) }
    }
}
