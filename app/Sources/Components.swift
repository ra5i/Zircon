import SwiftUI

enum Palette {
    private static func dyn(_ dark: UIColor, _ light: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
    static let ink = dyn(UIColor(white: 0.96, alpha: 1), UIColor(red: 0.055, green: 0.059, blue: 0.067, alpha: 1))
    static let paper = dyn(UIColor(red: 0.055, green: 0.059, blue: 0.067, alpha: 1), UIColor(red: 0.965, green: 0.965, blue: 0.953, alpha: 1))
    static let surface = dyn(UIColor(red: 0.09, green: 0.094, blue: 0.106, alpha: 1), .white)
    static let surface2 = dyn(UIColor(red: 0.122, green: 0.125, blue: 0.141, alpha: 1), UIColor(red: 0.94, green: 0.94, blue: 0.93, alpha: 1))
    static let secondary = dyn(UIColor(white: 0.64, alpha: 1), UIColor(red: 0.35, green: 0.365, blue: 0.39, alpha: 1))
    static let rule = dyn(UIColor(white: 1, alpha: 0.1), UIColor(white: 0, alpha: 0.1))
    static let ok = dyn(UIColor(red: 0.30, green: 0.77, blue: 0.50, alpha: 1), UIColor(red: 0.12, green: 0.54, blue: 0.30, alpha: 1))
    static let bad = dyn(UIColor(red: 1, green: 0.42, blue: 0.38, alpha: 1), UIColor(red: 0.76, green: 0.21, blue: 0.18, alpha: 1))
}

/// Page background: paper with a soft light at the top.
struct Backdrop: View {
    var body: some View {
        ZStack {
            Palette.paper
            RadialGradient(colors: [Palette.secondary.opacity(0.16), .clear], center: .top, startRadius: 0, endRadius: 420)
                .frame(height: 520)
                .frame(maxHeight: .infinity, alignment: .top)
        }
        .ignoresSafeArea()
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Palette.surface)
                .shadow(color: .black.opacity(0.06), radius: 14, y: 6))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Palette.rule))
    }
}

/// Buttons shrink a little under the finger.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct PrimaryButton: View {
    let title: String
    let icon: String?
    let action: () -> Void
    init(_ title: String, icon: String? = nil, action: @escaping () -> Void) {
        self.title = title; self.icon = icon; self.action = action
    }
    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundColor(Palette.paper)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.ink))
        }
        .buttonStyle(PressStyle())
    }
}

struct SecondaryButton: View {
    let title: String
    let action: () -> Void
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }
    var body: some View {
        Button(action: action) {
            Text(title).font(.body.weight(.medium)).frame(maxWidth: .infinity, minHeight: 46)
                .foregroundColor(Palette.ink)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Palette.rule))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

struct StatusChip: View {
    let text: String
    private var color: Color {
        text.hasPrefix("Opened") ? Palette.ok : text.hasPrefix("Crashes") ? Palette.bad : Palette.secondary
    }
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(.caption.weight(.semibold))
        }
        .foregroundColor(color)
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(Capsule().fill(color.opacity(0.12)))
    }
}

// MARK: - Step list

/// The steps of a run: an empty circle while waiting, a turning arc while active,
/// and a filled circle that draws its checkmark once done.
struct StepList: View {
    let steps: [Step]
    private var doneCount: Int { steps.filter { $0.status == .done }.count }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    Text("\(doneCount) of \(steps.count)").font(.footnote.monospacedDigit()).foregroundColor(Palette.secondary)
                }
                ProgressBar(value: steps.isEmpty ? 0 : Double(doneCount) / Double(steps.count),
                            failed: steps.contains { $0.status == .failed })
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                    StepRow(step: step)
                        .reveal(Double(index) * 0.05)
                    if index < steps.count - 1 {
                        Connector(filled: step.status == .done)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var title: String {
        if steps.contains(where: { $0.status == .failed }) { return "Patching failed" }
        if !steps.isEmpty && doneCount == steps.count { return "Done" }
        return "Patching"
    }
}

struct StepRow: View {
    let step: Step
    var body: some View {
        HStack(spacing: 12) {
            StepCircle(status: step.status)
            Text(step.title)
                .font(.body.weight(step.status == .active ? .semibold : .regular))
                .foregroundColor(step.status == .waiting ? Palette.secondary : step.status == .failed ? Palette.bad : Palette.ink)
            Spacer()
        }
        .frame(minHeight: 30)
        .animation(.easeOut(duration: 0.25), value: step.status)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(step.title), \(label)")
    }
    private var label: String {
        switch step.status {
        case .waiting: return "waiting"
        case .active: return "in progress"
        case .done: return "done"
        case .failed: return "failed"
        }
    }
}

/// The short line between two circles; it fills in once the step above is done.
struct Connector: View {
    let filled: Bool
    var body: some View {
        ZStack(alignment: .top) {
            Capsule().fill(Palette.rule)
            Capsule().fill(Palette.ink).frame(height: filled ? 14 : 0)
        }
        .frame(width: 2, height: 14)
        .padding(.leading, 12)
        .animation(.easeInOut(duration: 0.35), value: filled)
    }
}

struct StepCircle: View {
    let status: Step.Status
    var body: some View {
        ZStack {
            switch status {
            case .waiting:
                Circle().stroke(Palette.rule, lineWidth: 2)
            case .active:
                Spinner()
            case .done:
                DoneCircle()
            case .failed:
                Circle().fill(Palette.bad)
                Image(systemName: "xmark").font(.system(size: 11, weight: .heavy)).foregroundColor(.white)
            }
        }
        .frame(width: 26, height: 26)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }
}

struct Spinner: View {
    var body: some View {
        TimelineView(.animation) { context in
            let angle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9 * 360
            ZStack {
                Circle().stroke(Palette.rule, lineWidth: 2)
                Circle().trim(from: 0, to: 0.3)
                    .stroke(Palette.ink, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    .rotationEffect(.degrees(angle))
            }
        }
    }
}

struct DoneCircle: View {
    @State private var drawn = false
    var body: some View {
        ZStack {
            Circle().fill(Palette.ink).scaleEffect(drawn ? 1 : 0.55)
            Checkmark().trim(from: 0, to: drawn ? 1 : 0)
                .stroke(Palette.paper, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                .padding(7.5)
        }
        .onAppear {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { drawn = true }
            UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
        }
    }
}

struct Checkmark: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.05))
        p.addLine(to: CGPoint(x: r.minX + r.width * 0.36, y: r.maxY - r.height * 0.08))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.12))
        return p
    }
}

struct ProgressBar: View {
    let value: Double
    let failed: Bool
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.surface2)
                Capsule().fill(failed ? Palette.bad : Palette.ink)
                    .frame(width: max(6, geo.size.width * value))
            }
        }
        .frame(height: 6)
        .animation(.spring(response: 0.6, dampingFraction: 0.9), value: value)
        .accessibilityHidden(true)
    }
}

/// Big checkmark shown when a copy is ready.
struct SuccessBadge: View {
    @State private var drawn = false
    @State private var ring = false
    var body: some View {
        ZStack {
            Circle().stroke(Palette.ok.opacity(ring ? 0 : 0.5), lineWidth: 2).scaleEffect(ring ? 1.6 : 1)
            Circle().fill(Palette.ok).scaleEffect(drawn ? 1 : 0.4)
            Checkmark().trim(from: 0, to: drawn ? 1 : 0)
                .stroke(Color.white, style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                .padding(13)
        }
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.55).delay(0.1)) { drawn = true }
            withAnimation(.easeOut(duration: 0.9).delay(0.25)) { ring = true }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        .accessibilityHidden(true)
    }
}

/// Live patcher output, shown in debug mode.
struct Console: View {
    let lines: [String]
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                        Text(line).font(.system(size: 11, design: .monospaced))
                            .foregroundColor(line.hasPrefix("✗") ? Palette.bad : Palette.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .id(i)
                    }
                }
                .padding(10)
                .textSelection(.enabled)
            }
            .frame(maxHeight: 200)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.surface2))
            .onChange(of: lines.count) { count in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(count - 1, anchor: .bottom) }
            }
        }
    }
}

// MARK: - Mark

/// The Zircon mark (assets/brand/mark.svg): a block cut on a slant, the right piece raised.
/// The pieces slide into place on first appearance; while busy the right piece rises and falls.
struct Mark: View {
    var busy = false
    @State private var placed = false

    var body: some View {
        GeometryReader { geo in
            let unit = geo.size.width / 24
            TimelineView(.animation(paused: !busy)) { context in
                let lift = busy ? CGFloat(sin(context.date.timeIntervalSinceReferenceDate * 4)) * 1.2 * unit : 0
                ZStack {
                    MarkPieces(right: false).offset(x: placed ? 0 : -3 * unit)
                    MarkPieces(right: true).offset(x: placed ? 0 : 3 * unit, y: lift)
                }
                .foregroundColor(Palette.ink)
            }
        }
        .opacity(placed ? 1 : 0)
        .onAppear { withAnimation(.spring(response: 0.7, dampingFraction: 0.75)) { placed = true } }
        .accessibilityHidden(true)
    }
}

/// Two of the mark's four quads, in a 24-unit square.
struct MarkPieces: Shape {
    let right: Bool
    func path(in r: CGRect) -> Path {
        let s = r.width / 24
        let quads: [[(CGFloat, CGFloat)]] = right
            ? [[(15.4, 3.5), (21.5, 3.5), (21.5, 9.4), (13.9, 9.4)], [(13.4, 11.4), (21.5, 11.4), (21.5, 18.5), (11.6, 18.5)]]
            : [[(2.5, 5.5), (13.4, 5.5), (11.65, 12.4), (2.5, 12.4)], [(2.5, 14.4), (11.15, 14.4), (9.6, 20.5), (2.5, 20.5)]]
        var p = Path()
        for q in quads {
            p.addLines(q.map { CGPoint(x: r.minX + $0.0 * s, y: r.minY + $0.1 * s) })
            p.closeSubpath()
        }
        return p
    }
}

// MARK: - Entrance

private struct Reveal: ViewModifier {
    let delay: Double
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 10)
            .onAppear { withAnimation(.easeOut(duration: 0.45).delay(delay)) { shown = true } }
    }
}

extension View {
    /// Fades and lifts the view in when it first appears.
    func reveal(_ delay: Double = 0) -> some View { modifier(Reveal(delay: delay)) }
}
