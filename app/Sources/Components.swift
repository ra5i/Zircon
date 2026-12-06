import SwiftUI

/// Page background: the theme's paper with two faint lights that give each theme its colour.
/// Drawn once and kept still, so the materials above it never have to re-blur.
struct Backdrop: View {
    var body: some View {
        Canvas { g, size in
            g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.paper))
            let lights: [(x: Double, y: Double, color: Color)] = [(0.15, 0.06, Palette.lightA), (0.9, 0.32, Palette.lightB)]
            for l in lights {
                let c = CGPoint(x: size.width * l.x, y: size.height * l.y)
                let r = max(size.width, 320) * 0.85
                g.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                       with: .radialGradient(Gradient(colors: [l.color.opacity(0.6), l.color.opacity(0)]),
                                             center: c, startRadius: 0, endRadius: r))
            }
        }
        .drawingGroup()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// A content surface: the theme's surface colour over a thin material and a hairline edge. No shadow
/// or rim light: surfaces sit on the page, they don't float over it. Opaque with Reduce Transparency.
struct Glass: ViewModifier {
    var radius: CGFloat = 20
    @Environment(\.accessibilityReduceTransparency) private var opaque
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(Group {
                if opaque { shape.fill(Palette.surface) }
                else { shape.fill(.ultraThinMaterial).overlay(shape.fill(Palette.surface.opacity(0.82))) }
            })
            .overlay(shape.strokeBorder(Palette.rule, lineWidth: 0.5))
    }
}

extension View {
    func glass(radius: CGFloat = 20) -> some View { modifier(Glass(radius: radius)) }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 16) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
            .glass()
    }
}

/// Pressed controls dim and give a little under the finger.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.75 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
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
            Feedback.tap()
            action()
        } label: {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundColor(Palette.onAccent)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.accent))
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
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.surface2.opacity(0.85)))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

struct StatusChip: View {
    let text: String
    /// "Not tested" from the engine means nobody has run this build on a phone yet.
    private var label: String { text == "Not tested" ? "Runtime not tested" : text }
    private var color: Color {
        switch text {
        case "Compatible": return Palette.ok
        case "Not compatible": return Palette.bad
        default: return Palette.secondary
        }
    }
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).font(.caption.weight(.semibold))
        }
        .foregroundColor(color)
        .padding(.horizontal, 10).padding(.vertical, 4)
        .background(Capsule().fill(color.opacity(0.12)))
    }
}

// MARK: - Step list

/// The steps of a run. While it runs, the current stage leads and the full list is one tap away.
struct StepList: View {
    let steps: [Step]
    var expanded: Bool = false
    @State private var showAll = false
    private var doneCount: Int { steps.filter { $0.status == .done }.count }
    private var current: Step? { steps.first { $0.status == .failed } ?? steps.first { $0.status == .active } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if let current { StepCircle(status: current.status, progress: current.progress) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(current?.title ?? title).font(.headline)
                    Text("Stage \(min(doneCount + 1, steps.count)) of \(steps.count)")
                        .font(.footnote.monospacedDigit()).foregroundColor(Palette.secondary)
                }
                Spacer(minLength: 8)
                if let p = current?.progress, current?.status == .active {
                    Text("\(Int(p * 100))%").font(.footnote.monospacedDigit()).foregroundColor(Palette.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            ProgressBar(value: steps.isEmpty ? 0 : Double(doneCount) / Double(steps.count),
                        failed: steps.contains { $0.status == .failed })
            if expanded || showAll { rows } else {
                Button { withAnimation(.easeOut(duration: 0.22)) { showAll = true } } label: {
                    Text("Show all stages").font(.footnote.weight(.semibold)).foregroundColor(Palette.secondary)
                        .frame(minHeight: 32)
                }
                .buttonStyle(PressStyle())
            }
        }
    }

    var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                StepRow(step: step)
                if index < steps.count - 1 { Connector(filled: step.status == .done) }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var title: String {
        if steps.contains(where: { $0.status == .failed }) { return "Patching failed" }
        if !steps.isEmpty && doneCount == steps.count { return "Done" }
        return "Starting"
    }
}

/// The finished stages, collapsed under one line.
struct StageHistory: View {
    let steps: [Step]
    @State private var open = false
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.easeOut(duration: 0.22)) { open.toggle() } } label: {
                HStack {
                    Text("\(steps.filter { $0.status == .done }.count) stages completed")
                        .font(.footnote).foregroundColor(Palette.secondary)
                    Spacer()
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundColor(Palette.secondary)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .frame(minHeight: 32).contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(open ? "Hide stages" : "Show stages")
            if open { StepList(steps: steps, expanded: true).rows.transition(.opacity) }
        }
    }
}

struct StepRow: View {
    let step: Step
    var body: some View {
        HStack(spacing: 12) {
            StepCircle(status: step.status, progress: step.progress)
            Text(step.title)
                .font(.body.weight(step.status == .active ? .semibold : .regular))
                .foregroundColor(step.status == .waiting ? Palette.secondary : step.status == .failed ? Palette.bad : Palette.ink)
            Spacer()
            if step.status == .active, let p = step.progress {
                Text("\(Int(p * 100))%").font(.footnote.monospacedDigit()).foregroundColor(Palette.secondary)
                    .transition(.opacity)
            }
        }
        .frame(minHeight: 26)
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
            Capsule().fill(Palette.accent).frame(height: filled ? 10 : 0)
        }
        .frame(width: 2, height: 10)
        .padding(.leading, 10)
        .animation(.easeInOut(duration: 0.35), value: filled)
    }
}

struct StepCircle: View {
    let status: Step.Status
    var progress: Double? = nil
    var body: some View {
        ZStack {
            switch status {
            case .waiting:
                Circle().stroke(Palette.rule, lineWidth: 2)
            case .active:
                if let progress {
                    ZStack {
                        Circle().stroke(Palette.rule, lineWidth: 2)
                        Circle().trim(from: 0, to: max(0.04, progress))
                            .stroke(Palette.accent, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.easeOut(duration: 0.25), value: progress)
                    }
                } else {
                    Spinner()
                }
            case .done:
                DoneCircle()
            case .failed:
                Circle().fill(Palette.bad)
                Image(systemName: "xmark").font(.system(size: 11, weight: .heavy)).foregroundColor(.white)
            }
        }
        .frame(width: 22, height: 22)
        .transition(.opacity)
    }
}

/// A turning arc. The rotation is a Core Animation animation, so it costs nothing per frame on the main thread.
struct Spinner: View {
    @State private var turning = false
    var body: some View {
        ZStack {
            Circle().stroke(Palette.rule, lineWidth: 2)
            Circle().trim(from: 0, to: 0.3)
                .stroke(Palette.accent, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                .rotationEffect(.degrees(turning ? 360 : 0))
                .animation(.linear(duration: 0.9).repeatForever(autoreverses: false), value: turning)
        }
        .onAppear { turning = true }
    }
}

struct DoneCircle: View {
    @State private var drawn = false
    var body: some View {
        ZStack {
            Circle().fill(Palette.accent).scaleEffect(drawn ? 1 : 0.55)
            Checkmark().trim(from: 0, to: drawn ? 1 : 0)
                .stroke(Palette.onAccent, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                .padding(6.5)
        }
        .onAppear {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { drawn = true }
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
                Capsule().fill(failed ? Palette.bad : Palette.accent)
                    .frame(width: max(6, geo.size.width * value))
            }
        }
        .frame(height: 6)
        .animation(.spring(response: 0.6, dampingFraction: 0.9), value: value)
        .accessibilityHidden(true)
    }
}

/// The one completion mark: a green disc that draws its check.
struct SuccessBadge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false
    var body: some View {
        ZStack {
            Circle().fill(Palette.ok).scaleEffect(drawn ? 1 : 0.7)
            Checkmark().trim(from: 0, to: drawn ? 1 : 0)
                .stroke(Color.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                .padding(12)
        }
        .onAppear {
            if reduceMotion { drawn = true } else {
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8).delay(0.08)) { drawn = true }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Live patcher output, shown in debug mode.
struct Console: View {
    let lines: [String]
    /// Follows new output until the user scrolls it; "Latest" resumes.
    @State private var follow = true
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
            .simultaneousGesture(DragGesture(minimumDistance: 4).onChanged { _ in follow = false })
            .frame(height: 200)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.surface2.opacity(0.7)))
            .overlay(alignment: .bottomTrailing) {
                if !follow {
                    Button("Latest") { follow = true; proxy.scrollTo(lines.count - 1, anchor: .bottom) }
                        .font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Capsule().fill(Palette.surface)).padding(8)
                }
            }
            .onChange(of: lines.count) { count in
                if follow { proxy.scrollTo(count - 1, anchor: .bottom) }
            }
            .onAppear { proxy.scrollTo(lines.count - 1, anchor: .bottom) }
        }
    }
}

// MARK: - Mark

/// The Zircon mark (assets/brand/mark.svg): a block cut on a slant, the right piece raised.
/// The pieces slide into place on first appearance; while busy the right piece rises and falls.
struct Mark: View {
    var busy = false
    @State private var placed = false
    @State private var raised = false

    var body: some View {
        GeometryReader { geo in
            let unit = geo.size.width / 24
            ZStack {
                MarkPieces(right: false).offset(x: placed ? 0 : -3 * unit)
                MarkPieces(right: true).offset(y: raised ? -1.2 * unit : 0)
                    .animation(raised ? .easeInOut(duration: 0.8).repeatForever(autoreverses: true) : .easeOut(duration: 0.3),
                               value: raised)
                    .offset(x: placed ? 0 : 3 * unit)
            }
            .foregroundColor(Palette.ink)
        }
        .opacity(placed ? 1 : 0)
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.75)) { placed = true }
            bob(busy)
        }
        .onChange(of: busy, perform: bob)
        .accessibilityHidden(true)
    }

    /// While busy the right piece rises and falls. The repeating animation is attached to that piece
    /// only (above): started with withAnimation it also caught every layout change made with it, and
    /// the cards on the screen bobbed along.
    private func bob(_ on: Bool) {
        DispatchQueue.main.async { raised = on }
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

// MARK: - Sharing

/// System sheets, presented from the top UIKit view controller.
///
/// On jailbroken phones, tweaks are injected into Zircon too. A crash report from an iPhone 12 Pro Max
/// showed the share sheet dying while a theming tweak (SnowBoard) drew the AirDrop icon. So logs never go
/// through the share sheet: they are saved with the Files exporter, which draws no app icons. The share
/// sheet is kept only for handing the patched IPA to TrollStore, with AirDrop left out.
enum Share {
    @MainActor private static func top() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        guard var top = window?.rootViewController else { return nil }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    @MainActor private static func show(_ vc: UIViewController) {
        guard let top = top() else { return }
        if let popover = vc.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY - 100, width: 1, height: 1)
            popover.permittedArrowDirections = []
        }
        top.present(vc, animated: true)
    }

    /// The share sheet, for opening the patched copy in TrollStore.
    @MainActor static func present(_ items: [Any]) {
        guard !items.isEmpty else { return }
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        sheet.excludedActivityTypes = [.airDrop, .assignToContact, .addToReadingList, .print, .markupAsPDF,
                                       .openInIBooks, .saveToCameraRoll, .postToFacebook, .postToTwitter, .message, .mail]
        show(sheet)
    }

    /// The Files exporter: "Save to Files" without the share sheet.
    @MainActor static func saveToFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        show(UIDocumentPickerViewController(forExporting: urls, asCopy: true))
    }

    /// Opens the Files app at a folder in Zircon's Documents.
    @MainActor static func openInFiles(_ folder: URL) {
        guard let url = URL(string: "shareddocuments://" + folder.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!) else { return }
        UIApplication.shared.open(url)
    }
}
