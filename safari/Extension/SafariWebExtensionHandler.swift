// Native side of the extension. The rules run entirely in Safari; this handler
// only answers the extension's version query and keeps no data.
import Foundation
import SafariServices

final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let reply = NSExtensionItem()
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        reply.userInfo = [SFExtensionMessageKey: ["version": version]]
        context.completeRequest(returningItems: [reply])
    }
}
