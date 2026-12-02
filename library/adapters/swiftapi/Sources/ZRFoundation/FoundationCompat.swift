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
