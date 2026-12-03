// Foundation Swift APIs that moved in iOS 18 for iOS 16. Exported under the
// Foundation names.
import Foundation

@inline(never)
func zrData<S: StringProtocol>(_ s: S, _ encoding: String.Encoding, _ lossy: Bool) -> Data? {
    s.data(using: encoding, allowLossyConversion: lossy)   // iOS 16: StringProtocol extension
}

extension String {
    public func data(using encoding: String.Encoding, allowLossyConversion: Bool = false) -> Data? {
        zrData(self, encoding, allowLossyConversion)
    }
}

// MARK: URL / URLComponents with encodingInvalidCharacters (iOS 17)

// Characters that may appear in a URL string unescaped (RFC 3986 reserved and
// unreserved characters, plus '%' so existing escapes are kept).
private let zrURLAllowed: CharacterSet = {
    var s = CharacterSet.urlQueryAllowed
    s.formUnion(.urlPathAllowed); s.formUnion(.urlFragmentAllowed); s.formUnion(.urlHostAllowed); s.formUnion(.urlUserAllowed)
    s.insert(charactersIn: "%#[]@!$&'()*+,;=:/?")
    return s
}()

private func zrEncodeInvalid(_ string: String) -> String {
    string.addingPercentEncoding(withAllowedCharacters: zrURLAllowed) ?? string
}

extension URL {
    public init?(string: __shared String, encodingInvalidCharacters: Bool) {
        if let u = URL(string: string) { self = u; return }
        guard encodingInvalidCharacters, let u = URL(string: zrEncodeInvalid(string)) else { return nil }
        self = u
    }
}

extension URLComponents {
    public init?(string: __shared String, encodingInvalidCharacters: Bool) {
        if let c = URLComponents(string: string) { self = c; return }
        guard encodingInvalidCharacters, let c = URLComponents(string: zrEncodeInvalid(string)) else { return nil }
        self = c
    }
}

// MARK: AttributedString views (internal entry points of newer Foundation's
// inlinable code), implemented with the public collection API.

extension AttributedString.CharacterView {
    public var _count: Int { count }
    public func _index(_ i: AttributedString.Index, offsetBy distance: Int) -> AttributedString.Index {
        index(i, offsetBy: distance)
    }
    public func _index(_ i: AttributedString.Index, offsetBy distance: Int, limitedBy limit: AttributedString.Index) -> AttributedString.Index? {
        index(i, offsetBy: distance, limitedBy: limit)
    }
}

extension AttributedString.UnicodeScalarView {
    public var _count: Int { count }
}

extension String {
    public init(_characters: AttributedString.CharacterView) {
        self.init(_characters)
    }
}

// URL.<component>(percentEncoded:) (iOS 16): iOS 16.0-16.1 Foundation traps
// when the URL has no such component (verified on the iOS 16.1 simulator for
// host, path, query, fragment, user and password). Apps' imports of these are
// routed here (replace_16.1.txt); the values come from URLComponents.
extension URL {
    private var zrComponents: URLComponents? { URLComponents(url: self, resolvingAgainstBaseURL: true) }
    public func host(percentEncoded: Bool = true) -> String? {
        guard let c = zrComponents else { return nil }
        return percentEncoded ? c.percentEncodedHost : c.host
    }
    public func path(percentEncoded: Bool = true) -> String {
        guard let c = zrComponents else { return "" }
        return percentEncoded ? c.percentEncodedPath : c.path
    }
    public func query(percentEncoded: Bool = true) -> String? {
        guard let c = zrComponents else { return nil }
        return percentEncoded ? c.percentEncodedQuery : c.query
    }
    public func fragment(percentEncoded: Bool = true) -> String? {
        guard let c = zrComponents else { return nil }
        return percentEncoded ? c.percentEncodedFragment : c.fragment
    }
    public func user(percentEncoded: Bool = true) -> String? {
        guard let c = zrComponents else { return nil }
        return percentEncoded ? c.percentEncodedUser : c.user
    }
    public func password(percentEncoded: Bool = true) -> String? {
        guard let c = zrComponents else { return nil }
        return percentEncoded ? c.percentEncodedPassword : c.password
    }
}
