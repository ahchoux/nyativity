import AppKit
import ApplicationServices

/// What the user is looking at right now.
struct Snapshot: Equatable {
    var appName: String
    var bundleID: String
    var url: String?
    var title: String?
    var isBrowser: Bool

    private var components: URLComponents? { url.flatMap { URLComponents(string: $0) } }

    /// Host without a leading "www.", lowercased.
    var host: String? {
        guard let h = components?.host?.lowercased(), !h.isEmpty else { return nil }
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }
    var path: String { components?.path ?? "" }
    /// Browser-internal pages (new tab, settings) that we shouldn't judge.
    var isInternalPage: Bool {
        guard let u = url?.lowercased() else { return false }
        return ["chrome://", "chrome-extension://", "about:", "arc://", "edge://", "brave://", "favorites://", "topsites://", "vivaldi://"]
            .contains { u.hasPrefix($0) } || u.isEmpty
    }
}

enum Browsers {
    /// Chromium browsers share one AppleScript dictionary ("active tab of front window").
    static let chromium: Set<String> = [
        "com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary",
        "com.brave.Browser", "com.microsoft.edgemac", "com.vivaldi.Vivaldi",
        "company.thebrowser.Browser", "com.operasoftware.Opera",
    ]
    static let safari: Set<String> = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]
    /// No usable AppleScript tab access; we fall back to the window title (needs Accessibility permission).
    static let titleOnly: Set<String> = [
        "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.torproject.torbrowser",
        "com.duckduckgo.macos.browser", "app.zen-browser.zen", "org.mozilla.nightly",
    ]

    static func isBrowser(_ id: String) -> Bool {
        chromium.contains(id) || safari.contains(id) || titleOnly.contains(id)
    }
    static func isScriptable(_ id: String) -> Bool { chromium.contains(id) || safari.contains(id) }
}

final class ActivityMonitor: ObservableObject {
    @Published private(set) var snapshot: Snapshot?
    /// Browsers (by name) whose tab access the user has denied in Privacy > Automation.
    @Published private(set) var automationDenied: Set<String> = []
    /// True when a title-only browser (Firefox) is in use but Accessibility access is missing.
    @Published private(set) var needsAccessibility = false

    private let queue = DispatchQueue(label: "nyativity.activity")
    private var timer: Timer?
    private var scripts: [String: NSAppleScript] = [:]  // only touched on `queue`
    private var promptedForAccessibility = false

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.poll() }
        RunLoop.main.add(timer!, forMode: .common)
        poll()
    }

    private func poll() {
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let bid = app.bundleIdentifier ?? ""
        let name = app.localizedName ?? bid
        let pid = app.processIdentifier

        guard Browsers.isBrowser(bid) else {
            publish(Snapshot(appName: name, bundleID: bid, url: nil, title: nil, isBrowser: false), pid: pid)
            return
        }

        if !Browsers.isScriptable(bid), !AXIsProcessTrusted() {
            needsAccessibility = true
            if !promptedForAccessibility {
                promptedForAccessibility = true
                _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            }
        }

        queue.async { [weak self] in
            guard let self else { return }
            var url: String?
            var title: String?
            var denied = false
            if Browsers.isScriptable(bid) {
                let r = self.runScript(bundleID: bid)
                url = r.url; title = r.title; denied = r.denied
            }
            if url == nil, AXIsProcessTrusted() {
                title = title ?? Self.axWindowTitle(pid: pid)
            }
            let snap = Snapshot(appName: name, bundleID: bid, url: url, title: title, isBrowser: true)
            DispatchQueue.main.async {
                if denied { self.automationDenied.insert(name) } else if url != nil { self.automationDenied.remove(name) }
                if AXIsProcessTrusted() { self.needsAccessibility = false }
                self.publish(snap, pid: pid)
            }
        }
    }

    private func publish(_ snap: Snapshot, pid: pid_t) {
        // Drop stale async results if the user already switched away.
        if let front = NSWorkspace.shared.frontmostApplication, front.processIdentifier != pid { return }
        if snapshot != snap { snapshot = snap }
    }

    // MARK: AppleScript (Chrome, Brave, Edge, Arc, Safari, ...)

    private func runScript(bundleID: String) -> (url: String?, title: String?, denied: Bool) {
        let script: NSAppleScript
        if let cached = scripts[bundleID] {
            script = cached
        } else {
            let source: String
            if Browsers.safari.contains(bundleID) {
                source = "tell application id \"\(bundleID)\" to return (URL of current tab of front window) & linefeed & (name of current tab of front window)"
            } else {
                source = "tell application id \"\(bundleID)\" to return (URL of active tab of front window) & linefeed & (title of active tab of front window)"
            }
            guard let s = NSAppleScript(source: source) else { return (nil, nil, false) }
            scripts[bundleID] = s
            script = s
        }
        var err: NSDictionary?
        let result = script.executeAndReturnError(&err)
        if let err {
            let code = (err[NSAppleScript.errorNumber] as? Int) ?? 0
            return (nil, nil, code == -1743)  // -1743: not authorized to send Apple events
        }
        guard let text = result.stringValue else { return (nil, nil, false) }
        let parts = text.components(separatedBy: "\n")
        let url = parts.first.flatMap { $0.isEmpty ? nil : $0 }
        let title = parts.dropFirst().joined(separator: "\n")
        return (url ?? "", title.isEmpty ? nil : title, false)
    }

    // MARK: Accessibility (Firefox and friends)

    private static func axWindowTitle(pid: pid_t) -> String? {
        let app = AXUIElementCreateApplication(pid)
        var win: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &win) == .success,
              let win else { return nil }
        var title: CFTypeRef?
        let element = unsafeBitCast(win, to: AXUIElement.self)
        guard AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &title) == .success else { return nil }
        return title as? String
    }
}

// MARK: - Classification

enum Classifier {
    /// System chrome we never judge.
    private static let ignoredApps: Set<String> = [
        "loginwindow", "spotlight", "notification center", "control center", "dock",
        "securityagent", "usernotificationcenter", "nyativity",
    ]

    static func verdict(for s: Snapshot, goal: Goal, allowances: Set<String>) -> Verdict {
        let app = s.appName.lowercased()
        let bid = s.bundleID.lowercased()
        if ignoredApps.contains(app) || bid == "app.nyativity.mac" { return .unknown }

        // "This is fine" allowances for the current session.
        if allowances.contains(s.host ?? app) || allowances.contains(app) && !s.isBrowser { return .onTask }

        // The app itself is on the list (for a browser, this allows every page).
        if goal.allowedApps.contains(where: { $0.lowercased() == app || $0.lowercased() == bid }) { return .onTask }

        guard s.isBrowser else { return .offTask }

        if s.isInternalPage { return .unknown }
        if let host = s.host {
            let hostPath = host + s.path.lowercased()
            let ok = goal.allowedDomains.contains { raw in
                let d = raw.lowercased().trimmingCharacters(in: .whitespaces)
                if d.isEmpty { return false }
                if d.contains("/") { return hostPath.hasPrefix(d) }
                return host == d || host.hasSuffix("." + d)
            }
            return ok ? .onTask : .offTask
        }
        // No URL (e.g. Firefox): fall back to matching the window title against site names.
        if let title = s.title?.lowercased(), !title.isEmpty {
            let keywords = goal.allowedDomains.compactMap { keyword(from: $0) }
            return keywords.contains { title.contains($0) } ? .onTask : .offTask
        }
        return .unknown
    }

    /// "linkedin.com/jobs" -> "linkedin", "mail.google.com" -> "google"
    private static func keyword(from domain: String) -> String? {
        let hostPart = domain.lowercased().split(separator: "/").first.map(String.init) ?? ""
        let labels = hostPart.split(separator: ".")
        guard labels.count >= 2 else { return labels.first.map(String.init) }
        return String(labels[labels.count - 2])
    }
}
