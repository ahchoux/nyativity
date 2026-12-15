import Foundation

enum Verdict: String, Codable {
    case onTask, offTask, unknown
}

/// A thing you want to be doing, e.g. "Job search". Anything not listed counts as off-task.
struct Goal: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    /// App names (e.g. "Xcode") or bundle IDs that count as on-task.
    var allowedApps: [String]
    /// Domains (e.g. "linkedin.com") or domain+path prefixes ("linkedin.com/jobs") that count as on-task in a browser.
    var allowedDomains: [String]
    /// Words in a calendar event title that link the event to this goal (the goal name always counts).
    var keywords: [String] = []

    init(id: UUID = UUID(), name: String, allowedApps: [String], allowedDomains: [String], keywords: [String] = []) {
        self.id = id
        self.name = name
        self.allowedApps = allowedApps
        self.allowedDomains = allowedDomains
        self.keywords = keywords
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        allowedApps = try c.decode([String].self, forKey: .allowedApps)
        allowedDomains = try c.decode([String].self, forKey: .allowedDomains)
        keywords = try c.decodeIfPresent([String].self, forKey: .keywords) ?? []
    }

    static let defaults: [Goal] = [
        Goal(name: "Job search",
             allowedApps: ["Mail", "Preview", "Notes", "Pages", "Microsoft Word", "Obsidian", "Notion", "Notion Calendar", "TeXShop", "Claude"],
             allowedDomains: ["linkedin.com", "indeed.com", "glassdoor.com", "greenhouse.io", "lever.co",
                              "myworkdayjobs.com", "workday.com", "ashbyhq.com", "smartrecruiters.com", "icims.com",
                              "joinhandshake.com", "mail.google.com", "notion.so", "docs.google.com",
                              "drive.google.com", "calendar.google.com", "overleaf.com", "claude.ai"],
             keywords: ["job", "apply", "application", "resume", "interview", "career"]),
        Goal(name: "Coding",
             allowedApps: ["Xcode", "Terminal", "iTerm2", "Warp", "Ghostty", "Visual Studio Code", "Cursor", "Simulator", "Claude"],
             allowedDomains: ["github.com", "stackoverflow.com", "developer.apple.com", "claude.ai", "localhost",
                              "127.0.0.1", "developer.mozilla.org", "swift.org", "docs.python.org"],
             keywords: ["code", "coding", "leetcode", "neetcode", "build", "debug", "project"]),
        Goal(name: "Study",
             allowedApps: ["Notion", "Preview", "Notes", "Obsidian", "Anki", "Zotero", "Pages", "Microsoft Word"],
             allowedDomains: ["instructure.com", "docs.google.com", "scholar.google.com", "wikipedia.org",
                              "notion.so", "drive.google.com", "claude.ai"],
             keywords: ["study", "homework", "class", "exam", "reading", "lecture"]),
    ]
}

/// A contiguous stretch of time spent in one app/site. Stored so we can later match against the calendar.
struct Segment: Codable, Hashable {
    var start: Date
    var end: Date
    var app: String
    var domain: String?
    var verdict: Verdict

    var label: String { domain ?? app }
    var duration: TimeInterval { end.timeIntervalSince(start) }
}

struct SessionRecord: Codable, Identifiable, Hashable {
    var id = UUID()
    var goalID: UUID
    var goalName: String
    var start: Date
    var end: Date
    var plannedSeconds: Double
    var onTask: Double = 0
    var offTask: Double = 0
    var unknown: Double = 0
    var completed = false
    var segments: [Segment] = []

    var elapsed: Double { onTask + offTask + unknown }
    /// Share of judged time spent on task (unknown time, e.g. our own windows, is excluded).
    var focusRatio: Double {
        let judged = onTask + offTask
        return judged > 0 ? onTask / judged : 1
    }
}

struct TodoItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    /// The goal that was selected when the task was added (optional context only).
    var goalID: UUID?
    var done = false
    var createdAt = Date()
    var doneAt: Date?
}
