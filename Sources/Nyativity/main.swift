import AppKit
import SwiftUI

// Developer helper: `Nyativity --render-cats <dir>` writes a PNG of each cat mood and exits.
if let i = CommandLine.arguments.firstIndex(of: "--render-cats"), i + 1 < CommandLine.arguments.count {
    let dir = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    let moods: [(String, CatMood)] = [("idle", .idle), ("happy", .happy), ("suspicious", .suspicious), ("snarl", .snarl), ("sleeping", .sleeping)]
    let sheet = HStack(spacing: 0) {
        ForEach(moods, id: \.0) { _, mood in
            CatView(mood: mood, time: 1.0).frame(width: 240, height: 240).background(Color(red: 1, green: 0.975, blue: 0.94))
        }
    }
    MainActor.assumeIsolated {
        let renderer = ImageRenderer(content: sheet)
        renderer.scale = 1
        if let img = renderer.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: dir.appendingPathComponent("cats.png"))
        }
    }
    exit(0)
}

// Developer helper: `Nyativity --render-stats <dir>` renders the Stats charts with sample data.
if let i = CommandLine.arguments.firstIndex(of: "--render-stats"), i + 1 < CommandLine.arguments.count {
    let dir = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    let cal = Calendar.current
    let goal = Goal.defaults
    var recs: [SessionRecord] = []
    let now = Date()
    for d in 0..<7 {
        for k in 0..<2 {
            let g = goal[(d + k) % 3]
            let start = cal.date(bySettingHour: 9 + k * 3, minute: 10, second: 0, of: cal.date(byAdding: .day, value: -d, to: now)!)!
            var r = SessionRecord(goalID: g.id, goalName: g.name, start: start, end: start.addingTimeInterval(3000), plannedSeconds: 3000)
            let pattern: [(String, String?, Verdict, Double)] = [
                ("Google Chrome", "linkedin.com", .onTask, 1300 - Double(d * 80)), ("Xcode", nil, .onTask, 900),
                ("Google Chrome", "youtube.com", .offTask, 240 + Double(d * 60)), ("Messages", nil, .offTask, 120),
                ("Google Chrome", "greenhouse.io", .onTask, 400)]
            var t = start
            for (app, dom, v, secs) in pattern {
                r.segments.append(Segment(start: t, end: t.addingTimeInterval(secs), app: app, domain: dom, verdict: v))
                if v == .onTask { r.onTask += secs } else { r.offTask += secs }
                t = t.addingTimeInterval(secs)
            }
            r.end = t; r.completed = true
            recs.append(r)
        }
    }
    MainActor.assumeIsolated {
        for (name, range) in [("stats-today", StatsRange.today), ("stats-week", .week)] {
            let view = StatsView(sessions: SessionStore(preview: recs), goals: GoalStore(), calendar: CalendarService(),
                                 range: range, scrollable: false)
                .frame(width: 700).background(Color.white).environment(\.colorScheme, .light)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            if let img = renderer.nsImage, let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: dir.appendingPathComponent("\(name).png"))
            }
        }
    }
    exit(0)
}

// Developer helper: `Nyativity --render-controls <dir>` renders the controls popover and prints its natural height.
if let i = CommandLine.arguments.firstIndex(of: "--render-controls"), i + 1 < CommandLine.arguments.count {
    let dir = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    MainActor.assumeIsolated {
        let goals = GoalStore(), sessions = SessionStore(preview: [])
        let model = TimerModel(goals: goals, sessions: sessions)
        let view = ControlView(model: model, goals: goals, sessions: sessions, calendar: CalendarService(),
                               todos: TodoStore(), actions: Actions(openStats: {}, openSettings: {}, quit: {}))
            .content.frame(width: 340).background(Color.white).environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        if let img = renderer.nsImage {
            print("natural height:", img.size.height)
            if let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: dir.appendingPathComponent("controls.png"))
            }
        }
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
