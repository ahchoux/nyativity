import AppKit
import Combine
import SwiftUI

enum Phase { case idle, focus, rest }

enum CatMood { case idle, happy, suspicious, snarl, sleeping }

final class TimerModel: ObservableObject {
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var paused = false
    @Published private(set) var remaining: TimeInterval = 0
    @Published private(set) var total: TimeInterval = 1
    @Published private(set) var verdict: Verdict = .unknown
    @Published private(set) var driftLevel = 0          // 0 fine, 1 warning, 2 snarl, 3 snarl + bigger
    @Published private(set) var panelScale: CGFloat = 1
    @Published private(set) var petStart = Date.distantPast
    @Published private(set) var celebrateUntil = Date.distantPast

    let monitor = ActivityMonitor()
    let goals: GoalStore
    let sessions: SessionStore

    private var timer: Timer?
    private var lastTick = Date()
    private var offStreak: TimeInterval = 0
    private var allowances = Set<String>()
    private var current: SessionRecord?
    private var segmentKey = ""
    private var bag = Set<AnyCancellable>()

    init(goals: GoalStore, sessions: SessionStore) {
        self.goals = goals
        self.sessions = sessions
        UserDefaults.standard.register(defaults: [
            "focusMinutes": 25, "breakMinutes": 5, "graceSeconds": 20,
            "catReactions": true, "autoStartBreak": true, "enlargeOnDrift": true,
        ])
        // Re-publish monitor changes so views showing the current app refresh.
        monitor.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        monitor.start()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer!, forMode: .common)
    }

    // MARK: Settings (UserDefaults so @AppStorage views stay in sync)

    private func int(_ key: String) -> Int { UserDefaults.standard.integer(forKey: key) }
    private func bool(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }

    var focusMinutes: Int { max(1, int("focusMinutes")) }
    var breakMinutes: Int { max(1, int("breakMinutes")) }
    var graceSeconds: Double { Double(max(5, int("graceSeconds"))) }
    var catReactions: Bool { bool("catReactions") }

    var selectedGoal: Goal? {
        let id = UserDefaults.standard.string(forKey: "selectedGoalID") ?? ""
        return goals.goals.first { $0.id.uuidString == id } ?? goals.goals.first
    }

    // MARK: Controls

    func start() {
        guard phase == .idle, let goal = selectedGoal else { return }
        total = Double(focusMinutes * 60)
        remaining = total
        allowances = []
        offStreak = 0
        driftLevel = 0
        segmentKey = ""
        current = SessionRecord(goalID: goal.id, goalName: goal.name, start: Date(), end: Date(), plannedSeconds: total)
        phase = .focus
        paused = false
        lastTick = Date()
    }

    func togglePause() {
        guard phase != .idle else { return }
        paused.toggle()
        lastTick = Date()
    }

    /// Ends the current focus session early (saved if it ran for at least 30 s) or skips a break.
    func stop() {
        if phase == .focus { finishFocus(completed: false) }
        phase = .idle
        paused = false
        driftLevel = 0
        panelScale = 1
    }

    func pet() { petStart = Date() }

    /// Short happy reaction, e.g. when a to-do is ticked off.
    func cheer() {
        petStart = Date()
        NSSound(named: "Pop")?.play()
    }

    /// "This is fine": counts the current site/app as on-task for the rest of this session.
    func allowCurrent() {
        guard let s = monitor.snapshot else { return }
        allowances.insert(s.host ?? s.appName.lowercased())
        offStreak = 0
        driftLevel = 0
    }

    /// Adds the current site (or app) to the session's goal permanently, so it's on-task from now on.
    func alwaysAllowCurrent() {
        guard let s = monitor.snapshot else { return }
        let goalID = current?.goalID ?? selectedGoal?.id
        if let goalID, let i = goals.goals.firstIndex(where: { $0.id == goalID }) {
            if s.isBrowser {
                if let host = s.host, !goals.goals[i].allowedDomains.contains(host) { goals.goals[i].allowedDomains.append(host) }
            } else if !goals.goals[i].allowedApps.contains(s.appName) {
                goals.goals[i].allowedApps.append(s.appName)
            }
        }
        allowCurrent()
    }

    // MARK: Ticking

    private func tick() {
        let now = Date()
        let dt = min(now.timeIntervalSince(lastTick), 2)
        lastTick = now

        // Always show a live verdict, even when idle, so you can see tracking work.
        if let snap = monitor.snapshot, let goal = selectedGoal {
            let v = Classifier.verdict(for: snap, goal: goal, allowances: allowances)
            if v != verdict { verdict = v }
        }

        guard phase != .idle, !paused else { return }

        if phase == .focus { account(dt: dt, now: now) }

        remaining -= dt
        if remaining <= 0 {
            if phase == .focus { endFocusNaturally() } else { endRest() }
        }
    }

    private func account(dt: TimeInterval, now: Date) {
        guard var rec = current else { return }
        switch verdict {
        case .onTask: rec.onTask += dt
        case .offTask: rec.offTask += dt
        case .unknown: rec.unknown += dt
        }

        let snap = monitor.snapshot
        let key = "\(snap?.appName ?? "?")|\(snap?.host ?? "")|\(verdict.rawValue)"
        if key != segmentKey || rec.segments.isEmpty {
            segmentKey = key
            rec.segments.append(Segment(start: now.addingTimeInterval(-dt), end: now,
                                        app: snap?.appName ?? "Unknown", domain: snap?.host, verdict: verdict))
        } else {
            rec.segments[rec.segments.count - 1].end = now
        }
        rec.end = now
        current = rec

        if verdict == .offTask { offStreak += dt } else { offStreak = 0 }
        let g = graceSeconds
        let level = offStreak >= g + 50 ? 3 : offStreak >= g + 25 ? 2 : offStreak >= g ? 1 : 0
        if level != driftLevel { driftLevel = level }
        let scale: CGFloat = (level >= 3 && catReactions && bool("enlargeOnDrift")) ? 1.6 : 1
        if scale != panelScale { panelScale = scale }
    }

    private func finishFocus(completed: Bool) {
        guard var rec = current else { return }
        rec.end = Date()
        rec.completed = completed
        if rec.elapsed >= 30 { sessions.add(rec) }
        current = nil
    }

    private func endFocusNaturally() {
        finishFocus(completed: true)
        NSSound(named: "Glass")?.play()
        celebrateUntil = Date().addingTimeInterval(6)
        driftLevel = 0
        panelScale = 1
        if UserDefaults.standard.bool(forKey: "autoStartBreak") {
            phase = .rest
            total = Double(breakMinutes * 60)
            remaining = total
        } else {
            phase = .idle
        }
    }

    private func endRest() {
        NSSound(named: "Tink")?.play()
        phase = .idle
        celebrateUntil = Date().addingTimeInterval(3)
    }

    // MARK: Presentation helpers

    func mood(at date: Date) -> CatMood {
        if date.timeIntervalSince(petStart) < 1.6 { return .happy }
        if date < celebrateUntil { return .happy }
        switch phase {
        case .idle: return .idle
        case .rest: return .sleeping
        case .focus:
            guard catReactions else { return .idle }
            switch driftLevel {
            case 0: return .idle
            case 1: return .suspicious
            default: return .snarl
            }
        }
    }

    var progress: Double {
        phase == .idle ? 1 : max(0, min(1, remaining / max(total, 1)))
    }

    var clockText: String {
        let secs = phase == .idle ? focusMinutes * 60 : Int(remaining.rounded(.up))
        return String(format: "%d:%02d", secs / 60, secs % 60)
    }

    var statusLine: String {
        guard let s = monitor.snapshot else { return "Waiting for activity…" }
        if s.isBrowser {
            let detail = s.host ?? s.title ?? "no tab info"
            return "\(s.appName) · \(detail)"
        }
        return s.appName
    }
}
