import SwiftUI
import AppKit
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var goals: GoalStore
    @ObservedObject var calendar: CalendarService
    @AppStorage("graceSeconds") private var graceSeconds = 20
    @AppStorage("autoStartBreak") private var autoStartBreak = true
    @AppStorage("enlargeOnDrift") private var enlargeOnDrift = true
    @AppStorage("catReactions") private var catReactions = true
    @State private var selection: UUID?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        TabView {
            goalsTab.tabItem { Label("Goals", systemImage: "target") }
            calendarTab.tabItem { Label("Calendar", systemImage: "calendar") }
            generalTab.tabItem { Label("General", systemImage: "gearshape") }
        }
        .frame(width: 640, height: 460)
        .padding()
    }

    private var goalsTab: some View {
        HSplitView {
            VStack(spacing: 0) {
                List(selection: $selection) {
                    ForEach(goals.goals) { Text($0.name).tag($0.id as UUID?) }
                }
                HStack {
                    Button { addGoal() } label: { Image(systemName: "plus") }
                    Button { removeGoal() } label: { Image(systemName: "minus") }
                        .disabled(selection == nil || goals.goals.count <= 1)
                    Spacer()
                }
                .padding(6)
            }
            .frame(minWidth: 150, maxWidth: 190)

            Group {
                if let idx = goals.goals.firstIndex(where: { $0.id == selection }) {
                    VStack(alignment: .leading, spacing: 10) {
                        TextField("Goal name", text: $goals.goals[idx].name).textFieldStyle(.roundedBorder)
                        Text("Apps that count as on-task (one per line, e.g. Xcode, Mail)").font(.caption).foregroundStyle(.secondary)
                        LinesEditor(lines: $goals.goals[idx].allowedApps).id(goals.goals[idx].id)
                        Text("Websites that count as on-task (one per line; domain or domain/path, e.g. linkedin.com/jobs)")
                            .font(.caption).foregroundStyle(.secondary)
                        LinesEditor(lines: $goals.goals[idx].allowedDomains).id(goals.goals[idx].id)
                        Text("Calendar event words that link an event to this goal (one per line; the goal name always counts)")
                            .font(.caption).foregroundStyle(.secondary)
                        LinesEditor(lines: $goals.goals[idx].keywords).id(goals.goals[idx].id).frame(height: 60)
                        Text("Anything not listed counts as off-task. Browsers themselves are judged by the page you are on.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.leading, 10)
                } else {
                    Text("Select a goal").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear { selection = selection ?? goals.goals.first?.id }
    }

    private var calendarTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch calendar.access {
            case .notDetermined:
                Text("Connect your calendar so Nyativity can compare your plan with what you actually did.")
                Button("Connect calendar") { calendar.requestAccess() }.buttonStyle(.borderedProminent)
            case .denied:
                Label("Calendar access is off.", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Button("Open Calendar permissions") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                }
            case .granted:
                Text("Calendars to use for your plan. Google, iCloud and Notion Calendar events appear here once the account is added in System Settings › Internet Accounts (or via Calendar › Add Account).")
                    .font(.caption).foregroundStyle(.secondary)
                List {
                    ForEach(calendar.calendars) { c in
                        Toggle(isOn: Binding(get: { calendar.isEnabled(c.id) },
                                             set: { calendar.setCalendar(c.id, enabled: $0) })) {
                            VStack(alignment: .leading) {
                                Text(c.title)
                                Text(c.source).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Text("\(calendar.todayEvents.count) events today from the selected calendars.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding()
    }

    private var generalTab: some View {
        Form {
            Toggle("Open Nyativity when I log in", isOn: Binding(
                get: { launchAtLogin },
                set: { setLaunchAtLogin($0) }))
            if let loginError { Text(loginError).font(.caption).foregroundStyle(.orange) }
            Toggle("Cat reactions (off = plain donut timer)", isOn: $catReactions)
            Toggle("Make the cat bigger when I keep drifting", isOn: $enlargeOnDrift)
            Toggle("Start a break automatically after each focus session", isOn: $autoStartBreak)
            Stepper("Grace period before the cat reacts: \(graceSeconds) s", value: $graceSeconds, in: 5...180, step: 5)
            Text("The cat only reacts after you have been continuously off-task this long. It escalates 25 s and 50 s later.")
                .font(.caption).foregroundStyle(.secondary)
            Divider()
            Button("Open Automation permissions (browser tab access)") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
            }
            Button("Open Accessibility permissions (Firefox window titles)") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
            }
            Button("Reveal data folder in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([Paths.directory])
            }
        }
        .padding()
    }

    private func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Couldn't change login item: \(error.localizedDescription). Install the app in /Applications first (./install_app.sh)."
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func addGoal() {
        let g = Goal(name: "New goal", allowedApps: [], allowedDomains: [])
        goals.goals.append(g)
        selection = g.id
    }

    private func removeGoal() {
        guard let sel = selection, goals.goals.count > 1 else { return }
        goals.goals.removeAll { $0.id == sel }
        selection = goals.goals.first?.id
    }
}

/// Multi-line editor for a [String] that keeps blank lines while typing.
struct LinesEditor: View {
    @Binding var lines: [String]
    @State private var text = ""

    var body: some View {
        TextEditor(text: $text)
            .font(.system(.body, design: .monospaced))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.3)))
            .onAppear { text = lines.joined(separator: "\n") }
            .onChange(of: text) { _, new in
                lines = new.split(whereSeparator: \.isNewline)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            }
    }
}
