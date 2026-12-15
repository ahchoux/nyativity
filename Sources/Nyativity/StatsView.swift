import SwiftUI
import Charts

enum StatsRange: String, CaseIterable, Identifiable {
    case today = "Today", week = "Last 7 days"
    var id: String { rawValue }
}

/// Chart colors: orange (on task) vs. blue (off task) stay distinguishable for color-blind readers.
enum ChartColors {
    static let on = Color(red: 0.95, green: 0.58, blue: 0.25)
    static let off = Color(red: 0.30, green: 0.46, blue: 0.74)
    static let scale: KeyValuePairs<String, Color> = ["On task": on, "Off task": off]
}

func formatDuration(_ secs: Double) -> String {
    let m = Int((secs / 60).rounded())
    return m >= 60 ? "\(m / 60)h \(m % 60)m" : "\(m)m"
}

// MARK: - Aggregation

struct StatsData {
    struct Bucket: Identifiable { let id = UUID(); var date: Date; var kind: String; var minutes: Double; var score: Int? = nil }
    struct Named: Identifiable { let id = UUID(); var name: String; var kind: String; var minutes: Double }

    var onSecs = 0.0, offSecs = 0.0
    var sessionCount = 0
    var records: [SessionRecord] = []
    var hourly: [Bucket] = []
    var daily: [Bucket] = []
    var perGoal: [Named] = []
    var distractions: [Named] = []
    var focusTop: [Named] = []

    var score: Int? { onSecs + offSecs > 0 ? Int((onSecs / (onSecs + offSecs) * 100).rounded()) : nil }

    init(sessions: [SessionRecord], range: StatsRange, now: Date = Date()) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let start = range == .today ? today : cal.date(byAdding: .day, value: -6, to: today)!
        let end = cal.date(byAdding: .day, value: 1, to: today)!
        records = sessions.filter { $0.start >= start && $0.start < end }
        sessionCount = records.count

        var hourOn: [Date: Double] = [:], hourOff: [Date: Double] = [:]
        var dayOn: [Date: Double] = [:], dayOff: [Date: Double] = [:]
        var goalOn: [String: Double] = [:], goalOff: [String: Double] = [:]
        var offLabels: [String: Double] = [:], onLabels: [String: Double] = [:]

        for r in records {
            for seg in r.segments where seg.verdict != .unknown {
                let on = seg.verdict == .onTask
                if on { onSecs += seg.duration; goalOn[r.goalName, default: 0] += seg.duration; onLabels[seg.label, default: 0] += seg.duration }
                else { offSecs += seg.duration; goalOff[r.goalName, default: 0] += seg.duration; offLabels[seg.label, default: 0] += seg.duration }

                // Split across hour boundaries so each hour gets its own share.
                var t = seg.start
                while t < seg.end {
                    let hourStart = cal.dateInterval(of: .hour, for: t)?.start ?? t
                    let chunkEnd = min(seg.end, hourStart.addingTimeInterval(3600))
                    let d = chunkEnd.timeIntervalSince(t)
                    if on { hourOn[hourStart, default: 0] += d } else { hourOff[hourStart, default: 0] += d }
                    t = chunkEnd
                }
                let day = cal.startOfDay(for: seg.start)
                if on { dayOn[day, default: 0] += seg.duration } else { dayOff[day, default: 0] += seg.duration }
            }
        }

        for h in Set(hourOn.keys).union(hourOff.keys).sorted() {
            hourly.append(Bucket(date: h, kind: "On task", minutes: (hourOn[h] ?? 0) / 60))
            hourly.append(Bucket(date: h, kind: "Off task", minutes: (hourOff[h] ?? 0) / 60))
        }
        for i in 0..<7 {
            guard let day = cal.date(byAdding: .day, value: i - 6, to: today) else { continue }
            let on = dayOn[day] ?? 0, off = dayOff[day] ?? 0
            let pct = on + off > 0 ? Int((on / (on + off) * 100).rounded()) : nil
            daily.append(Bucket(date: day, kind: "On task", minutes: on / 60))
            daily.append(Bucket(date: day, kind: "Off task", minutes: off / 60, score: pct))
        }
        for g in Set(goalOn.keys).union(goalOff.keys).sorted() {
            perGoal.append(Named(name: g, kind: "On task", minutes: (goalOn[g] ?? 0) / 60))
            perGoal.append(Named(name: g, kind: "Off task", minutes: (goalOff[g] ?? 0) / 60))
        }
        distractions = offLabels.sorted { $0.value > $1.value }.prefix(6)
            .map { Named(name: $0.key, kind: "Off task", minutes: $0.value / 60) }
        focusTop = onLabels.sorted { $0.value > $1.value }.prefix(6)
            .map { Named(name: $0.key, kind: "On task", minutes: $0.value / 60) }
    }
}

// MARK: - View

struct StatsView: View {
    @ObservedObject var sessions: SessionStore
    @ObservedObject var goals: GoalStore
    @ObservedObject var calendar: CalendarService
    @State var range: StatsRange = .today
    var scrollable = true

    var body: some View {
        let data = StatsData(sessions: sessions.sessions, range: range)
        if scrollable { ScrollView { content(data) }.frame(minWidth: 640, minHeight: 560) }
        else { content(data) }
    }

    private func content(_ data: StatsData) -> some View {
            VStack(alignment: .leading, spacing: 20) {
                Picker("", selection: $range) {
                    ForEach(StatsRange.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 260)

                tiles(data)

                if data.sessionCount == 0 {
                    Text(range == .today ? "No sessions yet today. Start a focus session from the cat’s controls."
                                         : "No sessions in the last 7 days.")
                        .foregroundStyle(.secondary)
                } else {
                    if range == .today { hourlyCard(data) } else { dailyCard(data) }
                    HStack(alignment: .top, spacing: 16) {
                        goalCard(data)
                        distractionCard(data)
                    }
                    focusCard(data)
                }

                if range == .today { planSection }

                if !data.records.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Sessions").font(.headline)
                        ForEach(data.records.reversed()) { SessionRow(record: $0); Divider() }
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Pieces

    private func tiles(_ d: StatsData) -> some View {
        HStack(spacing: 28) {
            stat(formatDuration(d.onSecs), "on task")
            stat(formatDuration(d.offSecs), "off task")
            stat(d.score.map { "\($0)%" } ?? "–", "focus score")
            stat("\(d.sessionCount)", d.sessionCount == 1 ? "session" : "sessions")
        }
    }

    private func stat(_ big: String, _ small: String) -> some View {
        VStack(alignment: .leading) {
            Text(big).font(.system(size: 26, weight: .bold, design: .rounded))
            Text(small).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func card<C: View>(_ title: String, _ subtitle: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func hourlyCard(_ d: StatsData) -> some View {
        card("Through the day", "Minutes tracked in each hour") {
            Chart(d.hourly) { b in
                BarMark(x: .value("Hour", b.date, unit: .hour), y: .value("Minutes", b.minutes))
                    .foregroundStyle(by: .value("Type", b.kind))
                    .cornerRadius(3)
            }
            .chartForegroundStyleScale(ChartColors.scale)
            .chartXAxis { AxisMarks(values: .stride(by: .hour)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.hour()) } }
            .chartYAxisLabel("min")
            .frame(height: 180)
        }
    }

    private func dailyCard(_ d: StatsData) -> some View {
        card("Last 7 days", "Minutes per day, with the focus score on top") {
            Chart(d.daily) { b in
                BarMark(x: .value("Day", b.date, unit: .day), y: .value("Minutes", b.minutes))
                    .foregroundStyle(by: .value("Type", b.kind))
                    .cornerRadius(3)
                    .annotation(position: .top, spacing: 2) {
                        if let s = b.score { Text("\(s)%").font(.caption2).foregroundStyle(.secondary) }
                    }
            }
            .chartForegroundStyleScale(ChartColors.scale)
            .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.abbreviated)) } }
            .chartYAxisLabel("min")
            .frame(height: 200)
        }
    }

    private func goalCard(_ d: StatsData) -> some View {
        card("By goal", "Minutes per goal") {
            Chart(d.perGoal) { n in
                BarMark(x: .value("Minutes", n.minutes), y: .value("Goal", n.name))
                    .foregroundStyle(by: .value("Type", n.kind))
                    .cornerRadius(3)
            }
            .chartForegroundStyleScale(ChartColors.scale)
            .frame(height: max(110, CGFloat(Set(d.perGoal.map(\.name)).count) * 42 + 40))
        }
    }

    private func distractionCard(_ d: StatsData) -> some View {
        card("Biggest distractions", "Off-task minutes by app or site") {
            if d.distractions.isEmpty {
                Text("No off-task time. Nice.").font(.callout).foregroundStyle(.secondary)
            } else {
                rankedChart(d.distractions, color: ChartColors.off)
            }
        }
    }

    private func focusCard(_ d: StatsData) -> some View {
        card("Where your focus went", "On-task minutes by app or site") {
            if d.focusTop.isEmpty {
                Text("No on-task time yet.").font(.callout).foregroundStyle(.secondary)
            } else {
                rankedChart(d.focusTop, color: ChartColors.on)
            }
        }
    }

    private func rankedChart(_ items: [StatsData.Named], color: Color) -> some View {
        Chart(items) { n in
            BarMark(x: .value("Minutes", n.minutes), y: .value("Name", n.name))
                .foregroundStyle(color)
                .cornerRadius(3)
                .annotation(position: .trailing, spacing: 4) {
                    Text(formatDuration(n.minutes * 60)).font(.caption2).foregroundStyle(.secondary)
                }
        }
        .chartYScale(domain: items.map(\.name))
        .chartXAxis(.hidden)
        .frame(height: CGFloat(items.count) * 32 + 16)
    }

    @ViewBuilder private var planSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Today's plan vs. what happened").font(.headline)
            switch calendar.access {
            case .notDetermined:
                Button("Connect calendar") { calendar.requestAccess() }
            case .denied:
                Text("Calendar access is off. Enable it in System Settings › Privacy & Security › Calendars.")
                    .font(.caption).foregroundStyle(.orange)
            case .granted:
                TimelineView(.everyMinute) { tl in
                    let rows = Plan.rows(events: calendar.todayEvents, goals: goals.goals,
                                         sessions: sessions.today, now: tl.date)
                    if rows.isEmpty {
                        Text("No timed events on your selected calendars today.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(rows) { PlanRowView(row: $0) }
                        let unplanned = Plan.unplannedSeconds(rows: rows, sessions: sessions.today, events: calendar.todayEvents)
                        if unplanned >= 60 {
                            Text("Unplanned focus: \(Int(unplanned / 60)) min outside any linked event")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}

private struct SessionRow: View {
    let record: SessionRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(record.goalName).font(.headline)
                if !record.completed { Text("ended early").font(.caption).foregroundStyle(.orange) }
                Spacer()
                Text(record.start.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
            }
            ProgressView(value: record.focusRatio).tint(record.focusRatio > 0.75 ? .green : (record.focusRatio > 0.5 ? .orange : .red))
            Text("\(Int(record.focusRatio * 100))% on task · \(Int(record.onTask / 60)) min on, \(Int(record.offTask / 60)) min off of \(Int(record.plannedSeconds / 60)) planned")
                .font(.caption)
            Text(topApps).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
        .padding(.vertical, 4)
    }

    private var topApps: String {
        var totals: [String: (secs: Double, verdict: Verdict)] = [:]
        for s in record.segments {
            let cur = totals[s.label]?.secs ?? 0
            totals[s.label] = (cur + s.duration, s.verdict)
        }
        let top = totals.sorted { $0.value.secs > $1.value.secs }.prefix(5)
        return top.map { "\($0.value.verdict == .offTask ? "✗" : "✓") \($0.key) \(max(1, Int($0.value.secs / 60)))m" }.joined(separator: "  ·  ")
    }
}

private struct PlanRowView: View {
    let row: Plan.Row

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(color).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.event.title).font(.callout).lineLimit(1)
                Text("\(row.event.start.formatted(date: .omitted, time: .shortened))–\(row.event.end.formatted(date: .omitted, time: .shortened))  ·  \(detail)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private var detail: String {
        let planned = Int(row.event.duration / 60)
        let on = Int(row.onTask / 60)
        switch row.status {
        case .unlinked:
            return row.tracked >= 60 ? "no goal linked · \(Int(row.tracked / 60)) min tracked" : "no goal linked"
        case .upcoming: return "\(row.goal?.name ?? "") · \(planned) min planned"
        case .inProgress: return "\(row.goal?.name ?? "") · \(on) of \(planned) min on task so far"
        case .onPlan, .partial, .missed: return "\(row.goal?.name ?? "") · \(on) of \(planned) min on task"
        }
    }
    private var icon: String {
        switch row.status {
        case .onPlan: return "checkmark.circle.fill"
        case .partial: return "circle.lefthalf.filled"
        case .missed: return "xmark.circle.fill"
        case .inProgress: return "play.circle.fill"
        case .upcoming: return "clock"
        case .unlinked: return "minus.circle"
        }
    }
    private var color: Color {
        switch row.status {
        case .onPlan: return .green
        case .partial: return .orange
        case .missed: return .red
        case .inProgress: return .blue
        default: return .secondary
        }
    }
}
