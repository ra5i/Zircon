import SwiftUI
import PhotosUI

struct Customize: View {
    @EnvironmentObject var session: Session
    let report: Report
    @State private var open = false
    @State private var pick = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                Feedback.tap()
                withAnimation(.easeOut(duration: 0.2)) { open.toggle() }
            } label: {
                HStack {
                    Text("Bundle ID and icon").font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.down").font(.footnote.weight(.bold))
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .foregroundColor(Palette.ink)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            if open {
                TextField(report.bundle_id ?? "com.example.app", text: $session.bundleID)
                    .font(.system(.footnote, design: .monospaced))
                    .keyboardType(.asciiCapable)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.surface2))
                    .accessibilityLabel("New bundle ID")
                Text(session.bundleIDValid ? "A new ID installs beside the original. Sign-ins don't carry over."
                                           : "Use letters, numbers, hyphens and dots, like com.example.app.")
                    .font(.caption)
                    .foregroundColor(session.bundleIDValid ? Palette.secondary : Palette.bad)
                HStack(spacing: 12) {
                    Group {
                        if let icon = session.icon { Image(uiImage: icon).resizable().scaledToFill() }
                        else { Image(systemName: "app.dashed").font(.title2).foregroundColor(Palette.secondary) }
                    }
                    .frame(width: 52, height: 52)
                    .background(Palette.surface2)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Button(session.icon == nil ? "Choose icon" : "Change icon") { pick = true }
                    Spacer()
                    if session.icon != nil {
                        Button("Original") { session.icon = nil }.foregroundColor(Palette.secondary)
                    }
                }
                .font(.subheadline.weight(.medium))
                .frame(minHeight: 52)
            }
        }
        .sheet(isPresented: $pick) { PhotoPicker { session.icon = $0 }.ignoresSafeArea() }
    }
}

struct PhotoPicker: UIViewControllerRepresentable {
    let done: (UIImage) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var cfg = PHPickerConfiguration()
        cfg.filter = .images
        let vc = PHPickerViewController(configuration: cfg)
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Box { Box(done: done) }

    final class Box: NSObject, PHPickerViewControllerDelegate {
        let done: (UIImage) -> Void
        init(done: @escaping (UIImage) -> Void) { self.done = done }

        func picker(_ vc: PHPickerViewController, didFinishPicking res: [PHPickerResult]) {
            vc.dismiss(animated: true)
            guard let item = res.first?.itemProvider, item.canLoadObject(ofClass: UIImage.self) else { return }
            item.loadObject(ofClass: UIImage.self) { [done] obj, _ in
                guard let img = obj as? UIImage else { return }
                DispatchQueue.main.async { done(img) }
            }
        }
    }
}

enum IconSet {
    static let files: [(String, CGFloat)] = [("ZirconIcon60x60@2x.png", 120), ("ZirconIcon60x60@3x.png", 180),
                                             ("ZirconIcon76x76@2x~ipad.png", 152),
                                             ("ZirconIcon83.5x83.5@2x~ipad.png", 167)]

    static func write(_ img: UIImage, to dir: URL) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = true
        for (name, side) in files {
            let box = CGRect(x: 0, y: 0, width: side, height: side)
            let data = UIGraphicsImageRenderer(size: box.size, format: fmt).pngData { ctx in
                UIColor.white.setFill()
                ctx.fill(box)
                let k = side / max(1, min(img.size.width, img.size.height))
                let w = img.size.width * k, h = img.size.height * k
                img.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
            }
            try data.write(to: dir.appendingPathComponent(name))
        }
    }
}
