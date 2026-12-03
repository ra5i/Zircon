// Accessibility.AccessibilityNotification (iOS 17) for iOS 16: each value posts
// the matching UIAccessibility notification. aliases.py exports this module's
// symbols under the Accessibility module name. Requirements of
// _AccessibilityNotifications are internal to this library: apps only call
// post() and use the conforming types' witness tables, all provided here.
import Foundation
import UIKit

public protocol _AccessibilityNotifications {
    var zrNotification: UIAccessibility.Notification { get }
    var zrArgument: Any? { get }
}

extension _AccessibilityNotifications {
    public func post() {
        let n = zrNotification, a = zrArgument
        if Thread.isMainThread { UIAccessibility.post(notification: n, argument: a) }
        else { DispatchQueue.main.async { UIAccessibility.post(notification: n, argument: a) } }
    }
}

public enum AccessibilityNotification {
    public struct LayoutChanged: _AccessibilityNotifications {
        let element: Any?
        public init(_ element: Any?) { self.element = element }
        public var zrNotification: UIAccessibility.Notification { .layoutChanged }
        public var zrArgument: Any? { element }
    }
    public struct ScreenChanged: _AccessibilityNotifications {
        let element: Any?
        public init(_ element: Any?) { self.element = element }
        public var zrNotification: UIAccessibility.Notification { .screenChanged }
        public var zrArgument: Any? { element }
    }
    public struct Announcement: _AccessibilityNotifications {
        let text: NSAttributedString
        public init(_ text: String) { self.text = NSAttributedString(string: text) }
        public init(_ text: NSAttributedString) { self.text = text }
        public init(_ text: AttributedString) { self.text = NSAttributedString(text) }
        public var zrNotification: UIAccessibility.Notification { .announcement }
        public var zrArgument: Any? { text }
    }
}
