// UIKit Swift APIs from iOS 17/18 implemented for iOS 16. Exported under the
// UIKit names. Builtin traits map to iOS 16 UITraitCollection properties;
// app-defined traits (UITraitDefinition conformances in the app) are stored
// per collection by ZirconSystemCompat, which also delivers trait-change
// registrations. ZirconSystemCompat is reached through dlsym, so the two
// frameworks do not link against each other.
import UIKit

// MARK: ZirconSystemCompat hooks

private func zrSym<T>(_ name: String, _ type: T.Type) -> T {
    guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else {   // RTLD_DEFAULT
        fatalError("ZIRCON: \(name) not found (ZirconSystemCompat missing)")
    }
    return unsafeBitCast(p, to: type)
}
private typealias CustomValuesFn = @convention(c) (UITraitCollection) -> NSDictionary
private typealias MakeCollectionFn = @convention(c) (UITraitCollection?, NSDictionary, NSDictionary) -> UITraitCollection
private typealias OverridesFn = @convention(c) (AnyObject) -> AnyObject
private typealias OverridesSetFn = @convention(c) (AnyObject, NSString, Bool, AnyObject?) -> Void
private typealias OverridesGetFn = @convention(c) (AnyObject, NSString, Bool) -> Unmanaged<AnyObject>?
private typealias RegisterHandlerFn = @convention(c) (AnyObject, NSArray, @convention(block) (AnyObject, UITraitCollection) -> Void) -> AnyObject
private typealias RegisterTargetFn = @convention(c) (AnyObject, NSArray, AnyObject?, Selector) -> AnyObject
private let zrCustomValues = zrSym("zircon_trait_custom_values", CustomValuesFn.self)
private let zrMakeCollection = zrSym("zircon_trait_collection", MakeCollectionFn.self)
private let zrOverrides = zrSym("zircon_trait_overrides", OverridesFn.self)
private let zrOverridesSet = zrSym("zircon_trait_overrides_set", OverridesSetFn.self)
private let zrOverridesGet = zrSym("zircon_trait_overrides_get", OverridesGetFn.self)
private let zrRegisterHandler = zrSym("zircon_register_trait_handler", RegisterHandlerFn.self)
private let zrRegisterTarget = zrSym("zircon_register_trait_target", RegisterTargetFn.self)

// MARK: Trait definitions

public protocol UITraitDefinition {
    associatedtype Value
    static var defaultValue: Value { get }
    static var identifier: String { get }
    static var name: String { get }
    static var affectsColorAppearance: Bool { get }
    static var _isPrivate: Bool { get }
    static var _defaultValueRepresentsUnspecified: Bool { get }
}

extension UITraitDefinition {
    public static var identifier: String { String(reflecting: Self.self) }
    public static var name: String { String(describing: Self.self) }
    public static var affectsColorAppearance: Bool { false }
    public static var _isPrivate: Bool { false }
    public static var _defaultValueRepresentsUnspecified: Bool { false }
}

// Builtin traits: identifier = Objective-C trait class name; value lives in
// the iOS 16 UITraitCollection property of the same meaning.
private let zrBuiltinKeys: [String: String] = [
    "UITraitUserInterfaceIdiom": "userInterfaceIdiom", "UITraitUserInterfaceStyle": "userInterfaceStyle",
    "UITraitLayoutDirection": "layoutDirection", "UITraitDisplayScale": "displayScale",
    "UITraitHorizontalSizeClass": "horizontalSizeClass", "UITraitVerticalSizeClass": "verticalSizeClass",
    "UITraitForceTouchCapability": "forceTouchCapability",
    "UITraitPreferredContentSizeCategory": "preferredContentSizeCategory", "UITraitDisplayGamut": "displayGamut",
    "UITraitAccessibilityContrast": "accessibilityContrast", "UITraitUserInterfaceLevel": "userInterfaceLevel",
    "UITraitLegibilityWeight": "legibilityWeight", "UITraitActiveAppearance": "activeAppearance",
]

public struct UITraitUserInterfaceIdiom: UITraitDefinition {
    public static var defaultValue: UIUserInterfaceIdiom { .unspecified }
    public static var identifier: String { "UITraitUserInterfaceIdiom" }
}
public struct UITraitUserInterfaceStyle: UITraitDefinition {
    public static var defaultValue: UIUserInterfaceStyle { .unspecified }
    public static var identifier: String { "UITraitUserInterfaceStyle" }
    public static var affectsColorAppearance: Bool { true }
}
public struct UITraitLayoutDirection: UITraitDefinition {
    public static var defaultValue: UITraitEnvironmentLayoutDirection { .unspecified }
    public static var identifier: String { "UITraitLayoutDirection" }
}
public struct UITraitHorizontalSizeClass: UITraitDefinition {
    public static var defaultValue: UIUserInterfaceSizeClass { .unspecified }
    public static var identifier: String { "UITraitHorizontalSizeClass" }
}
public struct UITraitVerticalSizeClass: UITraitDefinition {
    public static var defaultValue: UIUserInterfaceSizeClass { .unspecified }
    public static var identifier: String { "UITraitVerticalSizeClass" }
}
public struct UITraitPreferredContentSizeCategory: UITraitDefinition {
    public static var defaultValue: UIContentSizeCategory { .unspecified }
    public static var identifier: String { "UITraitPreferredContentSizeCategory" }
}
public struct UITraitLegibilityWeight: UITraitDefinition {
    public static var defaultValue: UILegibilityWeight { .unspecified }
    public static var identifier: String { "UITraitLegibilityWeight" }
}

// Key used for a trait: builtin -> (KVC key, false); app-defined -> (identifier, true).
private func zrKey<T: UITraitDefinition>(_ t: T.Type) -> (String, Bool) {
    if let k = zrBuiltinKeys[t.identifier] { return (k, false) }
    return (t.identifier, true)
}

// Boxing for values crossing into Objective-C storage.
private func zrBox<V>(_ v: V) -> AnyObject {
    if let r = v as? any RawRepresentable {
        let raw = r.rawValue
        if let i = raw as? Int { return NSNumber(value: i) }
        if let s = raw as? String { return s as NSString }
    }
    if let d = v as? Double { return NSNumber(value: d) }
    if let d = v as? CGFloat { return NSNumber(value: Double(d)) }
    if let b = v as? Bool { return NSNumber(value: b) }
    return v as AnyObject
}
private func zrUnbox<V>(_ o: Any?, _ type: V.Type) -> V? {
    guard let o = o else { return nil }
    if let v = o as? V { return v }
    if let n = o as? NSNumber {
        if let R = type as? any RawRepresentable.Type, let v = zrMake(R, n.intValue) as? V { return v }
    }
    if let s = o as? String, let R = type as? any RawRepresentable.Type, let v = zrMake(R, s) as? V { return v }
    return nil
}
private func zrMake<R: RawRepresentable>(_ t: R.Type, _ raw: Any) -> R? {
    (raw as? R.RawValue).flatMap(R.init(rawValue:))
}

private func zrValue<T: UITraitDefinition>(_ tc: UITraitCollection, _ trait: T.Type) -> T.Value {
    let (key, custom) = zrKey(trait)
    let raw: Any? = custom ? zrCustomValues(tc)[key] : tc.value(forKey: key)
    return zrUnbox(raw, T.Value.self) ?? trait.defaultValue
}

extension UITraitCollection {
    public subscript<T: UITraitDefinition>(trait: T.Type) -> T.Value
        where T.Value: RawRepresentable, T.Value.RawValue == Int {
        zrValue(self, trait)
    }
    public subscript<T: UITraitDefinition>(trait: T.Type) -> T.Value {
        zrValue(self, trait)
    }
    public subscript<T: UITraitDefinition>(trait: T.Type) -> T.Value where T.Value: RawRepresentable {
        zrValue(self, trait)
    }
    public subscript<T: UITraitDefinition>(trait: T.Type) -> Bool where T.Value == Bool {
        zrValue(self, trait)
    }
    public subscript<T: UITraitDefinition>(trait: T.Type) -> CGFloat where T.Value == CGFloat {
        zrValue(self, trait)
    }
    public subscript<T: UITraitDefinition>(trait: T.Type) -> CGFloat? where T.Value == CGFloat? {
        zrValue(self, trait)
    }

    public func modifyingTraits(_ mutations: (inout UIMutableTraits) -> Void) -> UITraitCollection {
        var builder: UIMutableTraits = ZRTraitBuilder()
        mutations(&builder)
        let b = builder as! ZRTraitBuilder
        return zrMakeCollection(self, b.values as NSDictionary, b.custom as NSDictionary)
    }
}

// MARK: Mutable traits

public protocol UIMutableTraits {
    subscript<T: UITraitDefinition>(trait: T.Type) -> T.Value
        where T.Value: RawRepresentable, T.Value.RawValue == Int { get set }
    subscript<T: UITraitDefinition>(trait: T.Type) -> T.Value { get set }
    subscript<T: UITraitDefinition>(trait: T.Type) -> T.Value where T.Value: RawRepresentable { get set }
    subscript<T: UITraitDefinition>(trait: T.Type) -> Bool where T.Value == Bool { get set }
    subscript<T: UITraitDefinition>(trait: T.Type) -> CGFloat where T.Value == CGFloat { get set }
    subscript<T: UITraitDefinition>(trait: T.Type) -> CGFloat? where T.Value == CGFloat? { get set }
}

extension UIMutableTraits {
    public var userInterfaceStyle: UIUserInterfaceStyle {
        get { self[UITraitUserInterfaceStyle.self] } set { self[UITraitUserInterfaceStyle.self] = newValue }
    }
    public var userInterfaceLevel: UIUserInterfaceLevel {
        get { self[ZRTraitUserInterfaceLevel.self] } set { self[ZRTraitUserInterfaceLevel.self] = newValue }
    }
    public var horizontalSizeClass: UIUserInterfaceSizeClass {
        get { self[UITraitHorizontalSizeClass.self] } set { self[UITraitHorizontalSizeClass.self] = newValue }
    }
    public var verticalSizeClass: UIUserInterfaceSizeClass {
        get { self[UITraitVerticalSizeClass.self] } set { self[UITraitVerticalSizeClass.self] = newValue }
    }
    public var preferredContentSizeCategory: UIContentSizeCategory {
        get { self[UITraitPreferredContentSizeCategory.self] } set { self[UITraitPreferredContentSizeCategory.self] = newValue }
    }
}

struct ZRTraitUserInterfaceLevel: UITraitDefinition {
    static var defaultValue: UIUserInterfaceLevel { .unspecified }
    static var identifier: String { "UITraitUserInterfaceLevel" }
}

// Collects values for modifyingTraits.
struct ZRTraitBuilder: UIMutableTraits {
    var values: [String: AnyObject] = [:]
    var custom: [String: AnyObject] = [:]
    subscript<T: UITraitDefinition>(trait: T.Type) -> T.Value where T.Value: RawRepresentable, T.Value.RawValue == Int {
        get { self[generic: trait] } set { self[generic: trait] = newValue }
    }
    subscript<T: UITraitDefinition>(trait: T.Type) -> T.Value {
        get { self[generic: trait] } set { self[generic: trait] = newValue }
    }
    public subscript<T: UITraitDefinition>(trait: T.Type) -> T.Value where T.Value: RawRepresentable {
        get { self[generic: trait] } set { self[generic: trait] = newValue }
    }
    public subscript<T: UITraitDefinition>(trait: T.Type) -> Bool where T.Value == Bool {
        get { self[generic: trait] } set { self[generic: trait] = newValue }
    }
    public subscript<T: UITraitDefinition>(trait: T.Type) -> CGFloat where T.Value == CGFloat {
        get { self[generic: trait] } set { self[generic: trait] = newValue }
    }
    public subscript<T: UITraitDefinition>(trait: T.Type) -> CGFloat? where T.Value == CGFloat? {
        get { self[generic: trait] } set { self[generic: trait] = newValue }
    }
    subscript<T: UITraitDefinition>(generic trait: T.Type) -> T.Value {
        get {
            let (k, c) = zrKey(trait)
            return zrUnbox(c ? custom[k] : values[k], T.Value.self) ?? trait.defaultValue
        }
        set {
            let (k, c) = zrKey(trait)
            if c { custom[k] = zrBox(newValue) } else { values[k] = zrBox(newValue) }
        }
    }
}

// traitOverrides: a view onto the environment's override storage.
public struct UITraitOverrides: UIMutableTraits {
    let storage: AnyObject
    init(_ env: AnyObject) { storage = zrOverrides(env) }
    public subscript<T: UITraitDefinition>(trait: T.Type) -> T.Value where T.Value: RawRepresentable, T.Value.RawValue == Int {
        get { self[generic: trait] } nonmutating set { self[generic: trait] = newValue }
    }
    public subscript<T: UITraitDefinition>(trait: T.Type) -> T.Value {
        get { self[generic: trait] } nonmutating set { self[generic: trait] = newValue }
    }
    public subscript<T: UITraitDefinition>(trait: T.Type) -> T.Value where T.Value: RawRepresentable {
        get { self[generic: trait] } nonmutating set { self[generic: trait] = newValue }
    }
    public subscript<T: UITraitDefinition>(trait: T.Type) -> Bool where T.Value == Bool {
        get { self[generic: trait] } nonmutating set { self[generic: trait] = newValue }
    }
    public subscript<T: UITraitDefinition>(trait: T.Type) -> CGFloat where T.Value == CGFloat {
        get { self[generic: trait] } nonmutating set { self[generic: trait] = newValue }
    }
    public subscript<T: UITraitDefinition>(trait: T.Type) -> CGFloat? where T.Value == CGFloat? {
        get { self[generic: trait] } nonmutating set { self[generic: trait] = newValue }
    }
    subscript<T: UITraitDefinition>(generic trait: T.Type) -> T.Value {
        get {
            let (k, c) = zrKey(trait)
            return zrUnbox(zrOverridesGet(storage, k as NSString, c)?.takeUnretainedValue(), T.Value.self) ?? trait.defaultValue
        }
        nonmutating set { let (k, c) = zrKey(trait); zrOverridesSet(storage, k as NSString, c, zrBox(newValue)) }
    }
    public func contains<T: UITraitDefinition>(_ trait: T.Type) -> Bool {
        let (k, c) = zrKey(trait); return zrOverridesGet(storage, k as NSString, c) != nil
    }
    public func remove<T: UITraitDefinition>(_ trait: T.Type) {
        let (k, c) = zrKey(trait); zrOverridesSet(storage, k as NSString, c, nil)
    }
    // The iOS 18 SDK takes the trait as an existential.
    public func contains(_ trait: UITraitDefinition.Type) -> Bool {
        func open<T: UITraitDefinition>(_ t: T.Type) -> Bool { contains(t) }
        return open(trait)
    }
    public func remove(_ trait: UITraitDefinition.Type) {
        func open<T: UITraitDefinition>(_ t: T.Type) { remove(t) }
        open(trait)
    }
}

extension UIView {
    public var traitOverrides: UITraitOverrides { get { UITraitOverrides(self) } set {} }
}
extension UIViewController {
    public var traitOverrides: UITraitOverrides { get { UITraitOverrides(self) } set {} }
}
extension UIPresentationController {
    public var traitOverrides: UITraitOverrides { get { UITraitOverrides(self) } set {} }
}
extension UIWindowScene {
    public var traitOverrides: UITraitOverrides { get { UITraitOverrides(self) } set {} }
}

// MARK: Trait change registration

// Objective-C trait class for builtins, identifier string for app-defined traits.
private func zrTraitList(_ traits: [UITraitDefinition.Type]) -> NSArray {
    traits.map { t -> AnyObject in
        let id = t.identifier
        if zrBuiltinKeys[id] != nil, let cls = NSClassFromString(id) { return cls }
        return id as NSString
    } as NSArray
}
private func zrRegister<A>(_ env: AnyObject, _ traits: [UITraitDefinition.Type],
                           _ handler: @escaping (A, UITraitCollection) -> Void) -> AnyObject {
    let block: @convention(block) (AnyObject, UITraitCollection) -> Void = { e, prev in
        if let a = e as? A { handler(a, prev) }
    }
    return zrRegisterHandler(env, zrTraitList(traits), block)
}

extension UIView {
    @discardableResult
    public func registerForTraitChanges<Self_: UITraitEnvironment>(_ traits: [UITraitDefinition.Type],
        handler: @escaping (Self_, UITraitCollection) -> Void) -> AnyObject { zrRegister(self, traits, handler) }
    @discardableResult
    public func registerForTraitChanges(_ traits: [UITraitDefinition.Type], action: Selector) -> AnyObject {
        zrRegisterTarget(self, zrTraitList(traits), nil, action)
    }
    @discardableResult
    public func registerForTraitChanges(_ traits: [UITraitDefinition.Type], target: Any, action: Selector) -> AnyObject {
        zrRegisterTarget(self, zrTraitList(traits), target as AnyObject, action)
    }
}
extension UIViewController {
    @discardableResult
    public func registerForTraitChanges<Self_: UITraitEnvironment>(_ traits: [UITraitDefinition.Type],
        handler: @escaping (Self_, UITraitCollection) -> Void) -> AnyObject { zrRegister(self, traits, handler) }
    @discardableResult
    public func registerForTraitChanges(_ traits: [UITraitDefinition.Type], action: Selector) -> AnyObject {
        zrRegisterTarget(self, zrTraitList(traits), nil, action)
    }
}
extension UIPresentationController {
    @discardableResult
    public func registerForTraitChanges<Self_: UITraitEnvironment>(_ traits: [UITraitDefinition.Type],
        handler: @escaping (Self_, UITraitCollection) -> Void) -> AnyObject { zrRegister(self, traits, handler) }
}
extension UIWindowScene {
    @discardableResult
    public func registerForTraitChanges<Self_: UITraitEnvironment>(_ traits: [UITraitDefinition.Type],
        handler: @escaping (Self_, UITraitCollection) -> Void) -> AnyObject { zrRegister(self, traits, handler) }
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

// MARK: Other iOS 17/18 UIKit Swift API

extension UIBackgroundConfiguration {
    public static func listCell() -> UIBackgroundConfiguration { .listPlainCell() }
}

extension UIView {
    // iOS 17 spring animation: duration + bounce mapped to damping ratio.
    public static func animate(springDuration duration: TimeInterval = 0.5, bounce: CGFloat = 0.0,
                               initialSpringVelocity: CGFloat = 0.0, delay: TimeInterval = 0,
                               options: UIView.AnimationOptions = [], animations: @escaping () -> Void,
                               completion: ((Bool) -> Void)? = nil) {
        let damping = bounce >= 0 ? 1.0 - bounce : 1.0 / (1.0 + bounce)
        UIView.animate(withDuration: duration, delay: delay, usingSpringWithDamping: max(0.01, min(1.0, damping)),
                       initialSpringVelocity: initialSpringVelocity, options: options,
                       animations: animations, completion: completion)
    }
}

// Generated asset symbols (iOS 17).
import ZRDeveloperToolsSupport
extension UIImage {
    public convenience init(resource: ZRDeveloperToolsSupport.ImageResource) {
        self.init(named: resource.name, in: resource.bundle, compatibleWith: nil)!
    }
}
extension UIColor {
    public convenience init(resource: ZRDeveloperToolsSupport.ColorResource) {
        self.init(named: resource.name, in: resource.bundle, compatibleWith: nil)!
    }
}
