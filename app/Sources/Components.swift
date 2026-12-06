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
    static let highlight = dyn(UIColor(white: 1, alpha: 0.14), UIColor(white: 1, alpha: 0.9))
    static let shadow = dyn(UIColor(white: 0, alpha: 0.35), UIColor(red: 0.1, green: 0.12, blue: 0.2, alpha: 0.07))
    static let gridLine = dyn(UIColor(white: 1, alpha: 0.06), UIColor(white: 0, alpha: 0.06))
    static let lightA = dyn(UIColor(red: 0.32, green: 0.42, blue: 0.62, alpha: 0.28), UIColor(red: 0.58, green: 0.66, blue: 0.82, alpha: 0.32))
    static let lightB = dyn(UIColor(red: 0.45, green: 0.40, blue: 0.36, alpha: 0.16), UIColor(red: 0.86, green: 0.80, blue: 0.72, alpha: 0.30))
}

/// Page background: paper, two soft lights and a registration grid that fades out down the page,
/// as on the banner. Drawn once and kept still: an animated backdrop under frosted glass made the
/// material re-blur every frame, which dropped the app to about 10 fps on an iPhone 12 Pro Max.
struct Backdrop: View {
    var body: some View {
        Canvas { g, size in
            g.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.paper))
            let lights: [(x: Double, y: Double, color: Color)] = [(0.15, 0.06, Palette.lightA), (0.9, 0.32, Palette.lightB)]
            for l in lights {
                let c = CGPoint(x: size.width * l.x, y: size.height * l.y)
                let r = max(size.width, 320) * 0.85
                g.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                       with: .radialGradient(Gradient(colors: [l.color, l.color.opacity(0)]),
                                             center: c, startRadius: 0, endRadius: r))
            }
            let step: CGFloat = 28, depth = size.height * 0.5
            var grid = Path()
            for x in stride(from: (size.width.truncatingRemainder(dividingBy: step)) / 2, through: size.width, by: step) {
                grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: depth))
            }
            for y in stride(from: 0, through: depth, by: step) {
                grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            g.stroke(grid, with: .linearGradient(Gradient(colors: [Palette.gridLine, Palette.gridLine.opacity(0)]),
                                                 startPoint: .zero, endPoint: CGPoint(x: 0, y: depth)),
                     lineWidth: 0.5)
        }
        .drawingGroup()   // rasterise once on the GPU
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// A frosted panel: material over the backdrop, a hairline edge and a faint highlight along the top.
struct Glass: ViewModifier {
    var radius: CGFloat = 22
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(shape.fill(.ultraThinMaterial)
                .overlay(shape.fill(Palette.surface.opacity(0.62)))
                .shadow(color: Palette.shadow, radius: 12, y: 6))
            .overlay(shape.strokeBorder(Palette.rule, lineWidth: 0.75))
            .overlay(shape.inset(by: 0.75).strokeBorder(
                LinearGradient(colors: [Palette.highlight, Palette.highlight.opacity(0)], startPoint: .top, endPoint: .center),
                lineWidth: 0.75))
    }
}

extension View {
    func glass(radius: CGFloat = 22) -> some View { modifier(Glass(radius: radius)) }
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
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).inset(by: 0.5)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .clear], startPoint: .top, endPoint: .center),
                              lineWidth: 0.75))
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
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.surface2.opacity(0.5)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.rule, lineWidth: 0.75))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

struct StatusChip: View {
    let text: String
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
                            .stroke(Palette.ink, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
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
        .frame(width: 26, height: 26)
        .transition(.scale(scale: 0.6).combined(with: .opacity))
    }
}

/// A turning arc. The rotation is a Core Animation animation, so it costs nothing per frame on the main thread.
struct Spinner: View {
    @State private var turning = false
    var body: some View {
        ZStack {
            Circle().stroke(Palette.rule, lineWidth: 2)
            Circle().trim(from: 0, to: 0.3)
                .stroke(Palette.ink, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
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
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.surface2.opacity(0.7)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.rule, lineWidth: 0.5))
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
    @State private var raised = false

    var body: some View {
        GeometryReader { geo in
            let unit = geo.size.width / 24
            ZStack {
                MarkPieces(right: false).offset(x: placed ? 0 : -3 * unit)
                MarkPieces(right: true).offset(x: placed ? 0 : 3 * unit, y: raised ? -1.2 * unit : 0)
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

    /// While busy the right piece rises and falls; one repeating animation, not a per-frame timeline.
    private func bob(_ on: Bool) {
        if on {
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { raised = true }
        } else {
            withAnimation(.easeOut(duration: 0.3)) { raised = false }
        }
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
