// UIMutableTraits members and builtin trait types used by iOS 18 apps (Gemini 1.2026).
// Values live in the iOS 16 UITraitCollection properties named in zrBuiltinKeys.
import UIKit

public struct UITraitAccessibilityContrast: UITraitDefinition {
    public static var defaultValue: UIAccessibilityContrast { .unspecified }
    public static var identifier: String { "UITraitAccessibilityContrast" }
}
public struct UITraitDisplayScale: UITraitDefinition {
    public static var defaultValue: CGFloat { 0 }
    public static var identifier: String { "UITraitDisplayScale" }
}

extension UIMutableTraits {
    public var layoutDirection: UITraitEnvironmentLayoutDirection {
        get { self[UITraitLayoutDirection.self] } set { self[UITraitLayoutDirection.self] = newValue }
    }
    public var legibilityWeight: UILegibilityWeight {
        get { self[UITraitLegibilityWeight.self] } set { self[UITraitLegibilityWeight.self] = newValue }
    }
    public var userInterfaceIdiom: UIUserInterfaceIdiom {
        get { self[UITraitUserInterfaceIdiom.self] } set { self[UITraitUserInterfaceIdiom.self] = newValue }
    }
    public var accessibilityContrast: UIAccessibilityContrast {
        get { self[UITraitAccessibilityContrast.self] } set { self[UITraitAccessibilityContrast.self] = newValue }
    }
    public var displayScale: CGFloat {
        get { self[UITraitDisplayScale.self] } set { self[UITraitDisplayScale.self] = newValue }
    }
}

/// iOS 17 protocol that apps call trait registration through generically; views and view
/// controllers satisfy it with the registerForTraitChanges methods in UIKitCompat.swift.
public protocol UITraitChangeObservable {
    @discardableResult
    func registerForTraitChanges<Self_: UITraitEnvironment>(_ traits: [UITraitDefinition.Type],
        handler: @escaping (Self_, UITraitCollection) -> Void) -> AnyObject
    @discardableResult
    func registerForTraitChanges(_ traits: [UITraitDefinition.Type], action: Selector) -> AnyObject
}
extension UIView: UITraitChangeObservable {}
extension UIViewController: UITraitChangeObservable {}
