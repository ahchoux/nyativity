import SwiftUI
import AppKit

struct Actions {
    var openStats: () -> Void
    var openSettings: () -> Void
    var quit: () -> Void
}

/// The popover with the start button and goal picker.
struct ControlView: View {
    @ObservedObject var model: TimerModel
    @ObservedObject var goals: GoalStore
    @ObservedObject var sessions: SessionStore
    @ObservedObject var calendar: CalendarService
    @ObservedObject var todos: TodoStore
    let actions: Actions
    @State private var newTask = ""
    @State private var contentHeight: CGFloat = 520
    @AppStorage("showOptions") private var showOptions = false

    @AppStorage("focusMinutes") private var focusMinutes = 25
    @AppStorage("breakMinutes") private var breakMinutes = 5
    @AppStorage("catReactions") private var catReactions = true
    @AppStorage("selectedGoalID") private var selectedGoalID = ""

    private var active: Bool { model.phase != .idle }

    /// Never taller than the screen space under the widget; scrolls when the content is longer.
    private var maxHeight: CGFloat {
        let screen = NSApp.windows.first(where: { $0 is FloatingPanel })?.screen ?? NSScreen.main
        return max(320, (screen?.visibleFrame.height ?? 800) - 180)
    }

    var body: some View {
        ScrollView(showsIndicators: true) {
            content
                .background(GeometryReader { Color.clear.preference(key: ContentHeightKey.self, value: $0.size.height) })
        }
        .onPreferenceChange(ContentHeightKey.self) { contentHeight = $0 }
        .frame(width: 340, height: min(contentHeight, maxHeight))
    }

    var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            upNext
            nowTracking

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text(active ? "Goal (locked during a session)" : "Goal").font(.caption).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 6)], alignment: .leading, spacing: 6) {
                    ForEach(goals.goals) { g in
                        let selected = g.id == model.selectedGoal?.id
                        Button { selectedGoalID = g.id.uuidString } label: {
                            Text(g.name)
                                .font(.callout.weight(selected ? .semibold : .regular))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .background(RoundedRectangle(cornerRadius: 8)
                                    .fill(selected ? Color.orange : Color.secondary.opacity(0.15)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .disabled(active)

            VStack(alignment: .leading, spacing: 4) {
                Text("Focus length").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Picker("", selection: $focusMinutes) {
                        Text("25").tag(25); Text("50").tag(50); Text("60").tag(60)
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    Stepper("\(focusMinutes) min", value: $focusMinutes, in: 5...180, step: 5)
                        .fixedSize()
                }
            }
            .disabled(active)

            buttons

            Divider()
            todoList

            DisclosureGroup("More options", isExpanded: $showOptions) {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Break length").font(.caption).foregroundStyle(.secondary)
                        Picker("", selection: $breakMinutes) {
                            Text("5 min").tag(5); Text("10 min").tag(10); Text("15 min").tag(15)
                        }
                        .pickerStyle(.segmented).labelsHidden()
                    }
                    .disabled(model.phase == .focus)
                    Toggle("Cat reactions (off = plain donut timer)", isOn: $catReactions)
                        .font(.callout)
                }
                .padding(.top, 6)
            }
            .font(.callout)

            Divider()
            HStack {
                Button("Stats") { actions.openStats() }
                Button("Settings") { actions.openSettings() }
                Spacer()
                Button("Quit") { actions.quit() }
            }
            .buttonStyle(.link)
        }
        .padding(14)
        .frame(width: 340)
    }

    @ViewBuilder private var upNext: some View {
        if calendar.access == .granted {
            TimelineView(.everyMinute) { tl in
                if let e = calendar.upNext(now: tl.date) {
                    let goal = Plan.goal(for: e, in: goals.goals)
                    let live = e.start <= tl.date
                    VStack(alignment: .leading, spacing: 4) {
                        Label("\(live ? "Now" : "Next"): \(e.title)", systemImage: "calendar")
                            .font(.callout).lineLimit(1)
                        Text("\(e.start.formatted(date: .omitted, time: .shortened))–\(e.end.formatted(date: .omitted, time: .shortened))"
                             + (goal.map { " · matches “\($0.name)”" } ?? " · no goal linked"))
                            .font(.caption).foregroundStyle(.secondary)
                        if let goal, model.phase == .idle, model.selectedGoal?.id != goal.id {
                            Button("Use “\(goal.name)”") { selectedGoalID = goal.id.uuidString }
                                .font(.caption)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.12)))
                } else {
                    Text("Nothing else on your calendar soon").font(.caption).foregroundStyle(.secondary)
                }
            }
        } else if calendar.access == .notDetermined {
            Button("Connect calendar to see your plan…") { calendar.requestAccess() }.font(.caption)
        }
    }

    private var todoList: some View {
        let open = todos.open(preferring: model.selectedGoal?.id)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("To-do").font(.headline)
                Spacer()
                Text("\(todos.doneToday.count) done today").font(.caption).foregroundStyle(.secondary)
            }
            if open.isEmpty {
                Text("Nothing on your list. Add what you want to get done.").font(.caption).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(open) { item in
                            HStack(alignment: .top, spacing: 8) {
                                Button {
                                    todos.toggle(item.id)
                                    model.cheer()
                                } label: { Image(systemName: "circle").foregroundStyle(.orange) }
                                    .buttonStyle(.plain)
                                Text(item.title).font(.callout).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                                if let g = goals.goals.first(where: { $0.id == item.goalID }) {
                                    Text(g.name).font(.caption2).foregroundStyle(.secondary)
                                        .padding(.horizontal, 5).padding(.vertical, 1)
                                        .background(Capsule().fill(Color.secondary.opacity(0.15)))
                                }
                                Button { todos.remove(item.id) } label: { Image(systemName: "xmark").font(.caption2) }
                                    .buttonStyle(.plain).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(maxHeight: 150)
            }
            HStack {
                TextField("Add a task…", text: $newTask)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addTask)
                    // The popover belongs to a non-activating panel; activate so the keyboard reaches the field.
                    .simultaneousGesture(TapGesture().onEnded { NSApp.activate(ignoringOtherApps: true) })
                Button("Add", action: addTask).disabled(newTask.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func addTask() {
        todos.add(newTask, goalID: model.selectedGoal?.id)
        newTask = ""
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            let today = sessions.today
            let mins = Int(today.reduce(0) { $0 + $1.elapsed } / 60)
            let on = today.reduce(0) { $0 + $1.onTask }, off = today.reduce(0) { $0 + $1.offTask }
            let pct = on + off > 0 ? Int(on / (on + off) * 100) : 0
            Text(today.isEmpty ? "No sessions yet today" : "Today: \(mins) min focused · \(pct)% on task")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var title: String {
        switch model.phase {
        case .idle: return "Ready when you are"
        case .focus: return model.paused ? "Paused" : "Focusing · \(model.selectedGoal?.name ?? "")"
        case .rest: return "Break time"
        }
    }

    private var nowTracking: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Circle().fill(verdictColor).frame(width: 9, height: 9)
                Text(model.statusLine).font(.callout).lineLimit(1).truncationMode(.middle)
            }
            Text(verdictText).font(.caption).foregroundStyle(.secondary)

            if !model.monitor.automationDenied.isEmpty {
                Label("Tab access is blocked for \(model.monitor.automationDenied.sorted().joined(separator: ", ")). Allow it in Privacy & Security › Automation.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
                Button("Open Automation settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
                }.font(.caption)
            }
            if model.monitor.needsAccessibility {
                Label("Firefox-style browsers need Accessibility access to read the page title.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
                Button("Open Accessibility settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }.font(.caption)
            }
        }
    }

    private var verdictColor: Color {
        switch model.verdict {
        case .onTask: return .green
        case .offTask: return .red
        case .unknown: return .gray
        }
    }
    private var verdictText: String {
        let goal = model.selectedGoal?.name ?? "goal"
        switch model.verdict {
        case .onTask: return "On task for “\(goal)”"
        case .offTask: return "Off task for “\(goal)”"
        case .unknown: return "Not judged"
        }
    }

    @ViewBuilder private var buttons: some View {
        HStack {
            switch model.phase {
            case .idle:
                Button { model.start() } label: { Label("Start focus", systemImage: "play.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large).tint(.orange)
            case .focus:
                Button(model.paused ? "Resume" : "Pause") { model.togglePause() }
                Button("Stop") { model.stop() }
                if model.verdict == .offTask {
                    Button("This session") { model.allowCurrent() }
                        .help("Count this app/site as on task for the rest of this session only")
                    Button("Always allow") { model.alwaysAllowCurrent() }
                        .help("Add this app/site to the goal's allowed list permanently")
                }
            case .rest:
                Button("Skip break") { model.stop() }
            }
        }
    }
}

private struct ContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}
