import Foundation
import UserNotifications

final class NotificationService: UNNotificationServiceExtension {
    private let completionLock = NSLock()
    private var handler: ((UNNotificationContent) -> Void)?
    private var fallback: UNNotificationContent?
    private var preparation: Task<Void, Never>?

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        handler = contentHandler
        fallback = request.content
        preparation = Task {
            let content = await NotificationBadgeCoordinator.shared.prepareRemote(request)
            guard !Task.isCancelled else { return }
            finish(content)
        }
    }

    override func serviceExtensionTimeWillExpire() {
        preparation?.cancel()
        if let fallback { finish(fallback) }
    }

    private func finish(_ content: UNNotificationContent) {
        let completion = completionLock.withLock {
            let completion = handler
            handler = nil
            return completion
        }
        completion?(content)
    }
}
