// Hand-written iOS 17/18 SwiftUI APIs reached by apps' normal screens.
import SwiftUI
import UIKit

// Animation completions (iOS 17): iOS 16 reports no animation end; the
// completion runs after a typical animation duration.
let zrAnimationCompletionDelay: TimeInterval = 0.35

public func withAnimation<Result>(_ animation: Animation? = .default, completionCriteria: AnimationCompletionCriteria = .logicallyComplete,
                                  _ body: () throws -> Result, completion: @escaping () -> Void) throws -> Result {
    let r = try withAnimation(animation, body)
    DispatchQueue.main.asyncAfter(deadline: .now() + (animation == nil ? 0 : zrAnimationCompletionDelay)) { completion() }
    return r
}

struct ZRSceneCapturedKey: EnvironmentKey { static let defaultValue = false }
struct ZRLabelsVisibilityKey: EnvironmentKey { static let defaultValue = Visibility.automatic }
struct ZRNavigationIndicatorVisibilityKey: EnvironmentKey { static let defaultValue = Visibility.automatic }
extension EnvironmentValues {
    public var isSceneCaptured: Bool {
        get { self[ZRSceneCapturedKey.self] } set { self[ZRSceneCapturedKey.self] = newValue }
    }
    public var labelsVisibility: Visibility {
        get { self[ZRLabelsVisibilityKey.self] } set { self[ZRLabelsVisibilityKey.self] = newValue }
    }
    public var navigationIndicatorVisibility: Visibility {
        get { self[ZRNavigationIndicatorVisibilityKey.self] } set { self[ZRNavigationIndicatorVisibilityKey.self] = newValue }
    }
}

extension Color {
    public init(_ resolved: ZRColorResolved) {
        self.init(.sRGB, red: Double(resolved.red), green: Double(resolved.green), blue: Double(resolved.blue), opacity: Double(resolved.opacity))
    }
}

extension View {
    // popover(attachmentAnchor:) without arrowEdge (iOS 18): iOS 16 popover.
    public nonisolated func popover<Content: View>(isPresented: Binding<Bool>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                                                   @ViewBuilder content: @escaping () -> Content) -> some View {
        popover(isPresented: isPresented, attachmentAnchor: attachmentAnchor, arrowEdge: .top, content: content)
    }
    public nonisolated func popover<Item: Identifiable, Content: View>(item: Binding<Item?>, attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
                                                                       @ViewBuilder content: @escaping (Item) -> Content) -> some View {
        popover(item: item, attachmentAnchor: attachmentAnchor, arrowEdge: .top, content: content)
    }
}

extension Picker {
    // currentValueLabel (iOS 18): the label is shown as on iOS 16.
    public init<V: View>(selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content,
                         @ViewBuilder label: () -> Label, @ViewBuilder currentValueLabel: () -> V) {
        self.init(selection: selection, content: content, label: label)
    }
}
