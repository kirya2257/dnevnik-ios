import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        let window = UIWindow(windowScene: windowScene)
        window.backgroundColor = SitePolicy.lightBackground
        window.rootViewController = WebViewController()
        self.window = window
        window.makeKeyAndVisible()
        Haptics.prepare()
        LaunchAnimationView.present(in: window)

        if let url = connectionOptions.urlContexts.first?.url {
            handle(url)
        }
    }

    /// Открытие приложения по ссылке (например, `dnevnik://home` — тап по Dynamic Island
    /// или Live Activity «Текущий урок»).
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard let url = URLContexts.first?.url else { return }
        handle(url)
    }

    /// `dnevnik://home` — показать главную страницу дневника.
    private func handle(_ url: URL) {
        guard url.scheme?.lowercased() == "dnevnik" else { return }
        guard let controller = window?.rootViewController as? WebViewController else { return }
        // При холодном старте вью может ещё не успеть загрузиться — форсируем,
        // чтобы `openHome()` либо запомнил переход до разблокировки, либо выполнил его.
        controller.loadViewIfNeeded()
        controller.openHome()
    }
}
