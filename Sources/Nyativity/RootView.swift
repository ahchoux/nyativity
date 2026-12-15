import SwiftUI
import AppKit

/// The tiny floating widget: a progress ring with the cat inside.
struct RootView: View {
    @ObservedObject var model: TimerModel
    let controller: PanelController
    @AppStorage("catReactions") private var catReactions = true
    @State private var hover = false
    @State private var dragStart: (mouse: CGPoint, origin: CGPoint)?
    @State private var moved = false

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            let inset = s * 0.06
            let ringW = s * 0.07
            TimelineView(.animation(minimumInterval: 1.0 / 24)) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                let mood = model.mood(at: tl.date)
                let shake = (model.driftLevel >= 3 && catReactions && model.phase == .focus) ? sin(t * 38) * s * 0.012 : 0
                ZStack {
                    Circle()
                        .fill(Color(red: 1, green: 0.975, blue: 0.94))
                        .padding(inset)
                        .shadow(color: .black.opacity(0.25), radius: s * 0.035, y: s * 0.012)

                    Circle()
                        .stroke(ringTrack, lineWidth: ringW)
                        .padding(inset + ringW / 2)
                    Circle()
                        .trim(from: 0, to: model.progress)
                        .stroke(ringColor, style: StrokeStyle(lineWidth: ringW, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(inset + ringW / 2)
                        .opacity(model.paused ? 0.45 : 1)

                    if catReactions {
                        CatView(mood: mood, time: t)
                            .frame(width: s * 0.58, height: s * 0.58)
                            .offset(x: shake, y: s * 0.01)
                    } else {
                        Text(model.clockText)
                            .font(.system(size: s * 0.2, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Color(red: 0.37, green: 0.22, blue: 0.14))
                    }

                    hearts(at: tl.date, size: s)

                    if catReactions {
                        Text(model.paused ? "paused" : model.clockText)
                            .font(.system(size: s * 0.105, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, s * 0.05)
                            .padding(.vertical, s * 0.012)
                            .background(Capsule().fill(ringColor))
                            .position(x: s / 2, y: s - inset - s * 0.005)
                    }

                    if mood == .sleeping { zzz(t: t, size: s) }

                    if hover {
                        Button { controller.toggleControls() } label: {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: s * 0.12, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: s * 0.21, height: s * 0.21)
                                .background(Circle().fill(Color.black.opacity(0.55)))
                        }
                        .buttonStyle(.plain)
                        .position(x: s * 0.86, y: s * 0.14)
                    }
                }
                .frame(width: s, height: s)
                .contentShape(Circle())
                .gesture(dragGesture)
                .onHover { hover = $0 }
                .contextMenu {
                    Button("Controls…") { controller.toggleControls() }
                    Button(model.phase == .idle ? "Start focus" : "Stop") {
                        model.phase == .idle ? model.start() : model.stop()
                    }
                    Button("Stats…") { controller.actions.openStats() }
                    Button("Settings…") { controller.actions.openSettings() }
                    Divider()
                    Button("Quit Nyativity") { NSApp.terminate(nil) }
                }
            }
        }
    }

    // MARK: Pieces

    private var ringColor: Color {
        switch model.phase {
        case .idle: return Color(red: 0.86, green: 0.76, blue: 0.66)
        case .rest: return Color(red: 0.36, green: 0.69, blue: 0.70)
        case .focus:
            if model.driftLevel > 0 { return Color(red: 0.89, green: 0.33, blue: 0.29) }
            return Color(red: 0.95, green: 0.58, blue: 0.24)
        }
    }
    private var ringTrack: Color { Color(red: 0.93, green: 0.88, blue: 0.82) }

    private func hearts(at date: Date, size s: CGFloat) -> some View {
        let p = date.timeIntervalSince(model.petStart) / 1.6
        return ZStack {
            if p >= 0 && p < 1 {
                ForEach(0..<3, id: \.self) { i in
                    Image(systemName: "heart.fill")
                        .font(.system(size: s * (0.1 + 0.02 * Double(i))))
                        .foregroundStyle(Color(red: 0.98, green: 0.45, blue: 0.55))
                        .offset(x: s * (Double(i) - 1) * 0.2, y: -s * (0.12 + 0.3 * p + 0.05 * Double(i)))
                        .opacity(1 - p)
                }
            }
        }
    }

    private func zzz(t: Double, size s: CGFloat) -> some View {
        ZStack {
            ForEach(0..<2, id: \.self) { i in
                let phase = (t * 0.5 + Double(i) * 0.5).truncatingRemainder(dividingBy: 1)
                Text("z")
                    .font(.system(size: s * (0.1 + 0.05 * Double(i)), weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.36, green: 0.55, blue: 0.62))
                    .offset(x: s * (0.28 + 0.06 * phase), y: -s * (0.18 + 0.18 * phase))
                    .opacity(1 - phase)
            }
        }
    }

    /// Drag moves the window; a click without movement pets the cat.
    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in
                let m = NSEvent.mouseLocation
                if dragStart == nil {
                    dragStart = (m, controller.panel.frame.origin)
                    moved = false
                }
                guard let start = dragStart else { return }
                let dx = m.x - start.mouse.x, dy = m.y - start.mouse.y
                if abs(dx) + abs(dy) > 4 { moved = true }
                if moved { controller.panel.setFrameOrigin(CGPoint(x: start.origin.x + dx, y: start.origin.y + dy)) }
            }
            .onEnded { _ in
                if !moved && catReactions { model.pet() }
                dragStart = nil
            }
    }
}
