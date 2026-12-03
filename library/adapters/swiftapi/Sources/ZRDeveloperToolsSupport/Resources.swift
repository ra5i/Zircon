// DeveloperToolsSupport asset resources (iOS 17): the generated asset symbols
// (`Image(.icon)`, `UIImage(resource: .icon)`) name an asset in a bundle.
import Foundation

public struct ImageResource: Hashable, Sendable {
    public let name: String
    public let bundle: Bundle
    public init(name: String, bundle: Bundle) { self.name = name; self.bundle = bundle }
    public static func == (a: ImageResource, b: ImageResource) -> Bool { a.name == b.name && a.bundle == b.bundle }
    public func hash(into h: inout Hasher) { h.combine(name); h.combine(bundle) }
}

public struct ColorResource: Hashable, Sendable {
    public let name: String
    public let bundle: Bundle
    public init(name: String, bundle: Bundle) { self.name = name; self.bundle = bundle }
}
