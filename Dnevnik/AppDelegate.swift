import UIKit
import UserNotifications

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    /// Set when a notification launches the app before the web view exists.
    private var pendingNotificationURL: String?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    // MARK: UISceneSession Lifecycle

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }

    // MARK: Notification links

    /// Returns and clears the link from a notification that arrived before
    /// `WebViewController` was on screen (cold launch from a notification).
    func consumePendingNotificationTarget() -> String? {
        guard let target = pendingNotificationURL else { return nil }
        pendingNotificationURL = nil
        return target
    }

    private func handleNotificationTap(urlString: String?) {
        guard let target = urlString, !target.isEmpty else { return }
        if let controller = activeWindow?.rootViewController as? WebViewController, controller.isViewLoaded {
            controller.openNotificationURL(target)
        } else {
            pendingNotificationURL = target
        }
    }

    private var activeWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
    }
}

// MARK: - UNUserNotificationCenterDelegate

extension AppDelegate: UNUserNotificationCenterDelegate {

    /// Show grade notifications as banners even while the app is in the foreground.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    /// Open the diary page (for example `index.html?mark=5&subject=...`) when a notification is tapped.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let target = response.notification.request.content.userInfo["url"] as? String
        DispatchQueue.main.async { [weak self] in
            self?.handleNotificationTap(urlString: target)
        }
        completionHandler()
    }
}
