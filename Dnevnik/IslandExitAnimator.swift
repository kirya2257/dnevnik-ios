import UIKit

/// Анимация выхода из приложения «в Dynamic Island», как в Яндекс Go / Музыке / 2ГИС:
/// при уходе приложения в фон поверх окна на мгновение появляется его снимок,
/// который плавно сжимается и втягивается в область островка. Снимок живёт в
/// отдельном прозрачном окне поверх основного, не перехватывает касания и
/// убирается, как только анимация завершилась или приложение вернулось на экран.
final class IslandExitAnimator {
    static let shared = IslandExitAnimator()

    private var overlayWindow: UIWindow?
    private weak var sourceWindow: UIWindow?
    private var observers: [NSObjectProtocol] = []
    private var started = false

    /// Разрешить ли анимацию прямо сейчас (например, не проигрывать её поверх
    /// онбординга, системных запросов Face ID и открытых нативных окон).
    var canAnimate: (() -> Bool)?

    private init() {}

    /// Подписывается на переходы приложения в фон / возврат на экран. Вызывать один раз
    /// при старте (SceneDelegate).
    func start() {
        guard !started else { return }
        started = true
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.play()
        })
        observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.teardown()
        })
        observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.finishQuickly()
        })
    }

    // MARK: - Окна

    private func activeScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
    }

    private func keyWindow(in scene: UIWindowScene) -> UIWindow? {
        scene.windows.first(where: { $0.isKeyWindow && $0 !== overlayWindow })
            ?? scene.windows.first(where: { $0 !== overlayWindow && !$0.isHidden })
    }

    // MARK: - Анимация

    private func play() {
        guard canAnimate?() ?? true else { return }
        guard overlayWindow == nil, let scene = activeScene(), let source = keyWindow(in: scene) else { return }
        let bounds = source.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        guard let snapshot = source.snapshotView(afterScreenUpdates: false) else { return }
        if UIAccessibility.isReduceMotionEnabled { return }

        let overlay = UIWindow(windowScene: scene)
        overlay.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 2)
        overlay.backgroundColor = .clear
        overlay.isUserInteractionEnabled = false
        overlay.frame = bounds

        let host = UIView(frame: bounds)
        host.backgroundColor = .clear
        host.clipsToBounds = true
        host.layer.cornerRadius = 22
        host.layer.cornerCurve = .continuous
        snapshot.frame = bounds
        snapshot.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(snapshot)
        overlay.addSubview(host)
        overlay.isHidden = false
        overlayWindow = overlay
        sourceWindow = source

        // Центр Dynamic Island / «чёлки». Верхняя safe-area на iPhone 14 Pro и новее
        // равна ~59 pt, а центр островка — примерно половина от неё (~29 pt).
        let safeTop = source.safeAreaInsets.top
        let topInset = safeTop > 20 ? safeTop : max(scene.statusBarManager?.statusBarFrame.height ?? 24, 20)
        let targetY = topInset > 44 ? topInset * 0.5 : topInset * 0.62
        let islandWidth: CGFloat = 122

        let scaleX = min(max(islandWidth / bounds.width, 0.24), 0.42)
        let scaleY: CGFloat = 0.16
        let target = CGAffineTransform(translationX: 0, y: targetY - bounds.midY).scaledBy(x: scaleX, y: scaleY)

        // Пока идёт анимация, не даём случайным касаниям провалиться в приложение.
        source.isUserInteractionEnabled = false

        UIView.animate(
            withDuration: 0.30,
            delay: 0,
            options: [.curveEaseIn, .allowUserInteraction, .beginFromCurrentState]
        ) {
            host.transform = target
            host.alpha = 0.05
        } completion: { [weak self] _ in
            self?.teardown()
        }

        // Страховка: окно не должно «зависнуть» поверх приложения ни при каких условиях.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.teardown()
        }
    }

    /// Убирает снимок-анимацию выхода, как только приложение действительно
    /// перестало быть активным (системный снимок для переключателя приложений не
    /// должен содержать втягивающийся островок).
    private func finishQuickly() {
        guard overlayWindow != nil else { return }
        teardown()
    }

    private func teardown() {
        if let source = sourceWindow {
            source.isUserInteractionEnabled = true
        }
        sourceWindow = nil
        guard let overlay = overlayWindow else { return }
        overlayWindow = nil
        overlay.layer.removeAllAnimations()
        overlay.subviews.forEach { view in
            view.layer.removeAllAnimations()
            view.subviews.forEach { $0.layer.removeAllAnimations() }
        }
        overlay.isHidden = true
        overlay.windowScene = nil
    }
}
