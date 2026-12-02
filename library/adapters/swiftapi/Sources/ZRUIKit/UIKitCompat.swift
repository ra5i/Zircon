// UIKit Swift APIs from iOS 17 implemented for iOS 16. Exported under the
// UIKit names. The Objective-C classes they use (UIHoverStyle, UIShape, the
// UITrait* classes, -registerForTraitChanges:withAction:) come from
// ZirconSystemCompat and are reached through the Objective-C runtime.
import UIKit

// MARK: Traits

public protocol UITraitDefinition {
    // Name of the Objective-C trait class this definition stands for.
    static var _zrTraitClassName: String { get }
}

public struct UITraitHorizontalSizeClass: UITraitDefinition {
    public static var _zrTraitClassName: String { "UITraitHorizontalSizeClass" }
}

public struct UITraitVerticalSizeClass: UITraitDefinition {
    public static var _zrTraitClassName: String { "UITraitVerticalSizeClass" }
}

extension UIViewController {
    // Returns the registration object (an Objective-C object) as AnyObject:
    // the same single-pointer representation as `any UITraitChangeRegistration`.
    @discardableResult
    public func registerForTraitChanges(_ traits: [UITraitDefinition.Type], action: Selector) -> AnyObject {
        let classes: [AnyObject] = traits.compactMap { NSClassFromString($0._zrTraitClassName) }
        let sel = NSSelectorFromString("registerForTraitChanges:withAction:")
        typealias Fn = @convention(c) (AnyObject, Selector, NSArray, Selector) -> Unmanaged<AnyObject>
        let imp = unsafeBitCast(self.method(for: sel), to: Fn.self)
        return imp(self, sel, classes as NSArray, action).takeUnretainedValue()
    }
}

// MARK: Hover (iPadOS pointer hover; no visual effect on iOS 16)

public protocol UIHoverEffect {}

public struct UIHoverLiftEffect: UIHoverEffect {
    public init() {}
}

extension UIHoverEffect where Self == UIHoverLiftEffect {
    public static var lift: UIHoverLiftEffect { UIHoverLiftEffect() }
}

public struct UIShape {
    enum Kind { case rect, capsule, circle }
    let kind: Kind
    public static var circle: UIShape { UIShape(kind: .circle) }
    public static var rect: UIShape { UIShape(kind: .rect) }
    public static var capsule: UIShape { UIShape(kind: .capsule) }

    var objcShape: AnyObject? {
        guard let cls = NSClassFromString("UIShape") as? NSObject.Type else { return nil }
        let name: String
        switch kind { case .rect: name = "rectShape"; case .capsule: name = "capsuleShape"; case .circle: name = "circleShape" }
        return cls.perform(NSSelectorFromString(name))?.takeUnretainedValue()
    }
}

extension NSObject {
    // Stands for `UIHoverStyle.init(effect:shape:)`: an allocating initializer
    // of an Objective-C class extension has the same calling convention, and
    // `self` here is the UIHoverStyle class passed by the caller.
    public convenience init<E: UIHoverEffect>(effect: E, shape: UIShape?) {
        self.init()
        setValue(effect as AnyObject, forKey: "effect")
        setValue(shape?.objcShape, forKey: "shape")
        setValue(true, forKey: "enabled")
    }
}
