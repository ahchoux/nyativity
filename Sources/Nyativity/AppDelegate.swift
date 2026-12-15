import AppKit
import Combine
import SwiftUI

/// Borderless, always-on-top panel that doesn't steal focus from the app you're working in.
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class PanelController {
    static let baseSize: CGFloat = 92
    let panel: FloatingPanel
    private let popover = NSPopover()
    let actions: Actions
    private var bag = Set<AnyCancellable>()

    init(model: TimerModel, goals: GoalStore, sessions: SessionStore, calendar: CalendarService, todos: TodoStore, actions: Actions) {
        self.actions = actions
        let size = Self.baseSize
        panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: size, height: size),
                              styleMask: [.borderless, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false

        popover.behavior = .transient
        popover.contentViewController = NSHostingController(
            rootView: ControlView(model: model, goals: goals, sessions: sessions, calendar: calendar, todos: todos, actions: actions))

        let host = NSHostingView(rootView: RootView(model: model, controller: self))
        host.frame = NSRect(x: 0, y: 0, width: size, height: size)
        panel.contentView = host

        if let saved = UserDefaults.standard.string(forKey: "panelOrigin") {
            panel.setFrameOrigin(NSPointFromString(saved))
        } else if let screen = NSScreen.main {
            let f = screen.visibleFrame
            panel.setFrameOrigin(CGPoint(x: f.maxX - size - 24, y: f.maxY - size - 24))
        }

        NotificationCenter.default.publisher(for: NSWindow.didMoveNotification, object: panel)
            .sink { [weak self] _ in
                guard let self else { return }
                UserDefaults.standard.set(NSStringFromPoint(self.panel.frame.origin), forKey: "panelOrigin")
            }.store(in: &bag)

        // Grow the whole widget when the cat is really annoyed.
        model.$panelScale.removeDuplicates().sink { [weak self] scale in self?.resize(to: scale) }.store(in: &bag)

        panel.orderFrontRegardless()
    }

    private func resize(to scale: CGFloat) {
        let new = Self.baseSize * scale
        let c = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
        var rect = NSRect(x: c.x - new / 2, y: c.y - new / 2, width: new, height: new)
        if let vis = panel.screen?.visibleFrame {
            rect.origin.x = min(max(rect.origin.x, vis.minX), vis.maxX - new)
            rect.origin.y = min(max(rect.origin.y, vis.minY), vis.maxY - new)
        }
        panel.setFrame(rect, display: true, animate: true)
    }

    func toggleControls() {
        if popover.isShown { popover.performClose(nil); return }
        guard let view = panel.contentView else { return }
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }

    func toggleVisible() {
        panel.isVisible ? panel.orderOut(nil) : panel.orderFrontRegardless()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var goals: GoalStore!
    private var sessions: SessionStore!
    private var model: TimerModel!
    private var calendar: CalendarService!
    private var todos: TodoStore!
    private var panelController: PanelController!
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var statsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        goals = GoalStore()
        sessions = SessionStore()
        calendar = CalendarService()
        todos = TodoStore()
        model = TimerModel(goals: goals, sessions: sessions)
        let actions = Actions(
            openStats: { [weak self] in self?.showStats() },
            openSettings: { [weak self] in self?.showSettings() },
            quit: { NSApp.terminate(nil) })
        panelController = PanelController(model: model, goals: goals, sessions: sessions, calendar: calendar, todos: todos, actions: actions)
        buildStatusItem()
    }

    private func buildStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "NyativityStatusItem"
        statusItem.isVisible = true
        if let img = NSImage(systemSymbolName: "pawprint.fill", accessibilityDescription: "Nyativity") {
            img.isTemplate = true
            statusItem.button?.image = img
        } else {
            statusItem.button?.title = "🐾"
        }
        let menu = NSMenu()
        menu.addItem(item("Controls…", #selector(openControls)))
        menu.addItem(item("Start / stop focus", #selector(toggleSession)))
        menu.addItem(item("Show / hide cat", #selector(toggleCat)))
        menu.addItem(.separator())
        menu.addItem(item("Stats…", #selector(menuStats)))
        menu.addItem(item("Settings…", #selector(menuSettings)))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Nyativity", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = menu
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    @objc private func openControls() { panelController.panel.orderFrontRegardless(); panelController.toggleControls() }
    @objc private func toggleSession() { model.phase == .idle ? model.start() : model.stop() }
    @objc private func toggleCat() { panelController.toggleVisible() }
    @objc private func menuStats() { showStats() }
    @objc private func menuSettings() { showSettings() }

    private func showSettings() {
        settingsWindow = show(settingsWindow, title: "Nyativity Settings") { SettingsView(goals: self.goals, calendar: self.calendar) }
    }
    private func showStats() {
        statsWindow = show(statsWindow, title: "Nyativity Stats") { StatsView(sessions: self.sessions, goals: self.goals, calendar: self.calendar) }
    }

    private func show<V: View>(_ existing: NSWindow?, title: String, @ViewBuilder content: () -> V) -> NSWindow {
        let window = existing ?? {
            let w = NSWindow(contentViewController: NSHostingController(rootView: content()))
            w.title = title
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            w.isReleasedWhenClosed = false
            w.center()
            return w
        }()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        return window
    }
}
