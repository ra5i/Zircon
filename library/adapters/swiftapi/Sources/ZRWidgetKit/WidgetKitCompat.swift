// WidgetKit async API for iOS 16: currentConfigurations() wraps the
// completion-handler form that iOS 16 has.
import WidgetKit

extension WidgetCenter {
    public func currentConfigurations() async throws -> [WidgetInfo] {
        try await withCheckedThrowingContinuation { continuation in
            getCurrentConfigurations { continuation.resume(with: $0) }
        }
    }
}
