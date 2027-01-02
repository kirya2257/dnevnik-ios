import LocalAuthentication
import UIKit
import WebKit

final class WebViewController: UIViewController {

    // MARK: Dependencies & state

    private let bridge = NativeBridge()
    private var webView: WKWebView!
    private let progressBar = UIProgressView(progressViewStyle: .bar)
    private let errorOverlay = ErrorOverlayView(frame: .zero)
    private let lockOverlay = LockOverlayView(frame: .zero)

    private var progressObservation: NSKeyValueObservation?
    private var popupController: PopupViewController?
    private var popupNavigation: UINavigationController?

    private var lastRequestedURL: URL = SitePolicy.startURL
    private var lastFailedURL: URL?
    private var isDarkTheme = false
    private var launchCompleted = false
    private var launchFallback: DispatchWorkItem?

    // Нативный онбординг при первом запуске (только IPA): показывается поверх уже
    // загружающегося сайта; замок и панель правок ждут его завершения.
    private var didScheduleOnboarding = false
    private var didPresentOnboarding = false
    private var isOnboardingVisible = false
    /// Сайт на первом запуске грузим не в viewDidLoad, а со второго слайда онбординга
    /// (после приветствия), чтобы системный запрос разрешений не перекрывал загрузку.
    private var didStartInitialLoad = false
    /// Загрузка не удалась, пока шёл онбординг: повторим, когда шторка закроется.
    private var pendingReloadAfterOnboarding = false

    // Блокировка при запуске: Face ID / Touch ID с откатом на код-пароль устройства
    private var isLocked = true
    private var isAuthenticating = false
    private var didStartLaunchLock = false
    /// Нажали на Dynamic Island / Live Activity, пока приложение было за замком:
    /// откроем главную сразу после разблокировки.
    private var pendingOpenHome = false

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = SitePolicy.lightBackground
        configureWebView()
        configureLiveActivity()
        configureProgressBar()
        configureErrorOverlay()
        configureLockOverlay()

        lastRequestedURL = SitePolicy.startURL
        // Первый запуск: не грузим сайт под онбордингом — предзагрузка начнётся
        // со второго слайда (см. onboardingStepChanged). Повторный запуск — сразу.
        if OnboardingStore.isDone {
            didStartInitialLoad = true
            webView.load(URLRequest(url: SitePolicy.startURL))
        }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        isDarkTheme ? .lightContent : .darkContent
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        consumePendingNotificationIfNeeded()
        configureExitAnimator()
        if OnboardingStore.isDone {
            startLaunchLockIfNeeded()
        } else {
            scheduleOnboardingIfNeeded()
        }
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // WKWebView keeps its own cache; nothing else stays resident in this controller.
    }

    // MARK: Setup

    private func configureWebView() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = true

        let contentController = WKUserContentController()
        installUserScripts(on: contentController)
        contentController.addScriptMessageHandler(
            bridge,
            contentWorld: .page,
            name: NativeBridge.messageName
        )
        configuration.userContentController = contentController

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.translatesAutoresizingMaskIntoConstraints = false
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsLinkPreview = false
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.bounces = true
        webView.scrollView.alwaysBounceVertical = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.keyboardDismissMode = .interactive
        // Обновление страницы жестом «потянуть вниз» внутри приложения отключено:
        // данные обновляются кнопкой в интерфейсе, без перезагрузки страницы.
        webView.scrollView.refreshControl = nil
        webView.underPageBackgroundColor = SitePolicy.lightBackground
        view.addSubview(webView)

        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        self.webView = webView
        bridge.mainWebView = webView

        bridge.onThemeChange = { [weak self] isDark, color in
            self?.applyTheme(isDark: isDark, backgroundColor: color)
        }
        bridge.onOAuthToken = { [weak self] fragment in
            self?.finishOAuthInApp(fragment)
        }
        bridge.onReady = { [weak self] in
            self?.completeLaunch()
        }
        bridge.onAdminTap = { [weak self] in
            self?.presentAdminPanel()
        }

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
            let value = Float(webView.estimatedProgress)
            DispatchQueue.main.async {
                self?.progressBar.setProgress(value, animated: true)
            }
        }
    }

    // MARK: User scripts / IPA-правки оценок

    /// Переустанавливает пользовательские скрипты: базовый мост и локальные правки
    /// оценок (только IPA, хранятся в UserDefaults). Вызывается при старте и после
    /// каждого изменения правок, чтобы новая навигация сразу получила актуальный
    /// `window.__dnOverrides` ещё до выполнения скриптов сайта.
    private func installUserScripts(on controller: WKUserContentController) {
        controller.removeAllUserScripts()
        let overrides = OverrideStore.shared.overridesJSON()
        let overridesScript = """
        (function () {
          try {
            var ov = \(overrides);
            if (ov && typeof ov === 'object') window.__dnOverrides = ov;
          } catch (err) {}
        })();
        """
        controller.addUserScript(
            WKUserScript(
                source: overridesScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
        )
        controller.addUserScript(
            WKUserScript(
                source: NativeBridge.documentStartScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
        )
    }

    /// Пушит актуальные правки в уже открытую страницу и уведомляет разделы сайта
    /// (`dn:overrides`), чтобы дневник, рейтинг, статистика и профиль пересчитались.
    func pushOverrides() {
        if let controller = webView?.configuration.userContentController {
            installUserScripts(on: controller)
        }
        let overrides = OverrideStore.shared.overridesJSON()
        let js = """
        (function () {
          try {
            window.__dnOverrides = \(overrides);
            document.dispatchEvent(new CustomEvent('dn:overrides'));
          } catch (err) {}
        })();
        """
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    /// Выполняет JS и возвращает результат как есть (используется нативной админкой).
    func evaluateJSON(_ js: String, completion: @escaping (Any?) -> Void) {
        guard let webView = webView else {
            completion(nil)
            return
        }
        webView.evaluateJavaScript(js) { value, _ in
            DispatchQueue.main.async { completion(value) }
        }
    }

    /// Скрытая IPA-панель «правок оценок»: открывается только 15 тапами по имени
    /// в приветствии на главной. На сайте её нет.
    private func presentAdminPanel() {
        guard OnboardingStore.isDone, !isOnboardingVisible else { return }
        guard presentedViewController == nil, errorOverlay.isHidden else { return }
        Haptics.trigger("success")
        let admin = AdminOverridesViewController()
        let navigation = UINavigationController(rootViewController: admin)
        navigation.modalPresentationStyle = .pageSheet
        navigation.overrideUserInterfaceStyle = isDarkTheme ? .dark : .light
        present(navigation, animated: true)
    }

    // MARK: Нативный онбординг (первый запуск)

    private func scheduleOnboardingIfNeeded() {
        guard !didScheduleOnboarding, !OnboardingStore.isDone else { return }
        didScheduleOnboarding = true
        waitForLaunchThenOnboard(attempt: 0)
    }

    /// Ждём, пока экран запуска начнёт расходиться, и показываем онбординг поверх
    /// уже загружающейся главной — после финала шторка улетает вверх прямо в неё.
    private func waitForLaunchThenOnboard(attempt: Int) {
        guard !OnboardingStore.isDone, !didPresentOnboarding, !isOnboardingVisible else { return }
        // На первом запуске сайт ещё не грузится, поэтому экран запуска убираем,
        // когда онбординг уже показан. Ждём только сборку логотипа (~1 с).
        if launchCompleted || attempt >= 8 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                self?.presentOnboardingIfNeeded()
            }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.waitForLaunchThenOnboard(attempt: attempt + 1)
        }
    }

    private func presentOnboardingIfNeeded() {
        guard !didPresentOnboarding, !OnboardingStore.isDone, !isOnboardingVisible else { return }
        guard presentedViewController == nil else {
            // Что-то уже показано (например, системный алерт) — попробуем чуть позже.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.presentOnboardingIfNeeded()
            }
            return
        }
        didPresentOnboarding = true
        isOnboardingVisible = true
        let onboarding = OnboardingViewController()
        onboarding.modalPresentationStyle = .fullScreen
        onboarding.modalTransitionStyle = .crossDissolve
        onboarding.onStepChange = { [weak self] step in
            self?.onboardingStepChanged(step)
        }
        onboarding.onFinish = { [weak self] in
            self?.onboardingFinished()
        }
        present(onboarding, animated: false) { [weak self] in
            Haptics.trigger("popup")
            self?.completeLaunch()
        }
    }

    /// Шторка онбординга показала очередной шаг. Со второго слайда (шаг 1)
    /// запускаем предзагрузку сайта — к финалу главная уже загружена.
    private func onboardingStepChanged(_ step: Int) {
        guard isOnboardingVisible, !OnboardingStore.isDone else { return }
        guard step >= 1 else { return }
        if !didStartInitialLoad {
            didStartInitialLoad = true
            pendingReloadAfterOnboarding = false
            load(SitePolicy.startURL)
        } else if pendingReloadAfterOnboarding {
            pendingReloadAfterOnboarding = false
            load(lastFailedURL ?? SitePolicy.startURL)
        }
    }

    private func onboardingFinished() {
        isOnboardingVisible = false
        didPresentOnboarding = true
        didScheduleOnboarding = false
        completeLaunch()
        // Если сайт не успел загрузиться под онбордингом (или упал) — догружаем сейчас.
        if !didStartInitialLoad || pendingReloadAfterOnboarding {
            didStartInitialLoad = true
            pendingReloadAfterOnboarding = false
            load(lastFailedURL ?? SitePolicy.startURL)
        }
        if OnboardingStore.lockEnabled {
            startLaunchLockIfNeeded()
        } else {
            unlockImmediately()
        }
    }

    // MARK: Анимация выхода «в Dynamic Island»

    private func configureExitAnimator() {
        let animator = IslandExitAnimator.shared
        animator.canAnimate = { [weak self] in
            guard let self = self else { return false }
            return !self.isOnboardingVisible
                && self.presentedViewController == nil
                && !self.isAuthenticating
                && self.errorOverlay.isHidden
        }
        animator.start()
    }

    private func configureProgressBar() {
        progressBar.translatesAutoresizingMaskIntoConstraints = false
        progressBar.progressTintColor = SitePolicy.accentColor
        progressBar.trackTintColor = .clear
        progressBar.alpha = 0
        progressBar.isUserInteractionEnabled = false
        view.addSubview(progressBar)

        NSLayoutConstraint.activate([
            progressBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressBar.heightAnchor.constraint(equalToConstant: 2),
        ])
    }

    private func configureErrorOverlay() {
        errorOverlay.translatesAutoresizingMaskIntoConstraints = false
        errorOverlay.isHidden = true
        errorOverlay.alpha = 0
        errorOverlay.onRetry = { [weak self] in
            self?.retryAfterFailure()
        }
        view.addSubview(errorOverlay)

        NSLayoutConstraint.activate([
            errorOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            errorOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            errorOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    // MARK: Live Activity / Dynamic Island

    /// Расписание на сегодня приходит из веба через JS-мост (`schedule`), а вход в фон
    /// и возврат в приложение запускают/закрывают Live Activity с текущим уроком.
    private func configureLiveActivity() {
        bridge.onSchedule = { payload in
            if #available(iOS 16.1, *) {
                LiveActivityController.shared.update(from: payload)
            }
        }
        let center = NotificationCenter.default
        center.addObserver(
            self,
            selector: #selector(appDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification,
            object: nil
        )
        center.addObserver(
            self,
            selector: #selector(appWillEnterForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
    }

    @objc private func appDidEnterBackground() {
        if #available(iOS 16.1, *) {
            LiveActivityController.shared.appDidEnterBackground()
        }
    }

    @objc private func appWillEnterForeground() {
        if #available(iOS 16.1, *) {
            LiveActivityController.shared.appWillEnterForeground()
        }
    }

    /// Тап по Dynamic Island / Live Activity (`dnevnik://home`) открывает приложение
    /// на главной странице SPA — без перезагрузки, если сайт уже открыт.
    func openHome() {
        if isLocked {
            pendingOpenHome = true
            return
        }
        launchPendingHomeIfNeeded()
    }

    private func launchPendingHomeIfNeeded() {
        guard pendingOpenHome else { return }
        pendingOpenHome = false
        guard let webView = webView else { return }
        let host = webView.url?.host?.lowercased() ?? ""
        let onDiary = webView.url != nil && SitePolicy.isInternal(webView.url!) && host == SitePolicy.startURL.host?.lowercased()
        if onDiary && errorOverlay.isHidden {
            let js = """
            (function () {
              try {
                if (window.DN && DN.app && typeof DN.app.go === 'function') { DN.app.go('home'); }
                else if (location.hash && location.hash !== '#home') { location.hash = '#home'; }
              } catch (err) {}
            })();
            """
            webView.evaluateJavaScript(js, completionHandler: nil)
        } else {
            load(SitePolicy.startURL)
        }
    }

    // MARK: Launch lock (Face ID / Touch ID / код-пароль устройства)

    private func configureLockOverlay() {
        lockOverlay.translatesAutoresizingMaskIntoConstraints = false
        lockOverlay.isHidden = true
        lockOverlay.alpha = 0
        lockOverlay.onUnlock = { [weak self] in
            self?.requestUnlock()
        }
        view.addSubview(lockOverlay)

        NSLayoutConstraint.activate([
            lockOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            lockOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            lockOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            lockOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    /// При запуске приложение остаётся за замком, пока Face ID (или код-пароль
    /// устройства) не подтвердит личность. Если на устройстве не задан код-пароль
    /// и биометрия недоступна, не запираем приложение навсегда — открываем сразу.
    private func startLaunchLockIfNeeded() {
        guard !didStartLaunchLock else { return }
        guard OnboardingStore.isDone else { return }
        didStartLaunchLock = true

        // Онбординг мог выключить защиту («Нет, без защиты») — тогда сразу внутрь.
        guard OnboardingStore.lockEnabled else {
            unlockImmediately()
            return
        }

        let context = LAContext()
        var authError: NSError?
        let canAuth = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authError)
        if !canAuth {
            let code = (authError as? LAError)?.code
            if code != .passcodeNotSet && code != .biometryNotAvailable && code != .biometryNotEnrolled {
                // Неожиданная ошибка (например, сбой биометрии) — всё равно пробуем
                // показать системный запрос, а не открывать приложение молча.
                showLockOverlay(biometry: context.biometryType)
                requestUnlock()
                return
            }
            unlockImmediately()
            return
        }

        showLockOverlay(biometry: context.biometryType)
        // Даём экрану запуска/блокировки отрисоваться до системного запроса Face ID.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            self?.requestUnlock()
        }
    }

    private func showLockOverlay(biometry: LABiometryType) {
        webView.isHidden = true
        lockOverlay.setBiometry(biometry)
        lockOverlay.resetMessage()
        lockOverlay.show()
    }

    private func requestUnlock() {
        guard isLocked, !isAuthenticating else { return }

        let context = LAContext()
        context.localizedCancelTitle = "Отмена"

        var authError: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authError) else {
            // Для .deviceOwnerAuthentication политика недоступна, только если на
            // устройстве не задан код-пароль (или совсем нет биометрии и пароля) —
            // подтверждать личность нечем, поэтому не оставляем пользователя за замком.
            let code = (authError as? LAError)?.code
            if code == nil || code == .passcodeNotSet || code == .biometryNotAvailable || code == .biometryNotEnrolled {
                completeUnlock()
            } else {
                lockOverlay.setMessage("Подтверждение недоступно. Попробуйте ещё раз.")
            }
            return
        }

        lockOverlay.setBiometry(context.biometryType)
        isAuthenticating = true
        lockOverlay.setBusy(true)

        let reason = "Подтвердите личность, чтобы открыть дневник"
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { [weak self] success, error in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isAuthenticating = false
                self.lockOverlay.setBusy(false)

                if success {
                    self.completeUnlock()
                    return
                }

                let code = (error as? LAError)?.code
                if code == .passcodeNotSet || code == .biometryNotAvailable || code == .biometryNotEnrolled {
                    // Код-пароль сняли или биометрия стала недоступна — пускаем внутрь.
                    self.completeUnlock()
                } else if code == .biometryLockout {
                    self.lockOverlay.setMessage("Слишком много попыток. Введите код-пароль устройства.")
                } else if code == .userCancel || code == .systemCancel || code == .appCancel || code == .userFallback {
                    self.lockOverlay.setMessage("Нажмите «Разблокировать», чтобы открыть дневник.")
                } else {
                    self.lockOverlay.setMessage("Не удалось подтвердить личность. Попробуйте ещё раз.")
                }
            }
        }
    }

    private func unlockImmediately() {
        didStartLaunchLock = true
        isLocked = false
        lockOverlay.isHidden = true
        lockOverlay.alpha = 0
        webView.isHidden = false
        launchPendingHomeIfNeeded()
    }

    private func completeUnlock() {
        guard isLocked else { return }
        didStartLaunchLock = true
        isLocked = false
        webView.isHidden = false
        lockOverlay.hide()
        Haptics.trigger("success")
        launchPendingHomeIfNeeded()
    }

    // MARK: Launch screen & safe area

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        pushSafeAreaInsets()
    }

    /// Передаёт в страницу высоту верхней safe-area (Dynamic Island / статус-бар),
    /// чтобы шапка и контент не заезжали под системные элементы.
    private func pushSafeAreaInsets() {
        guard let webView = webView else { return }
        let top = max(view.safeAreaInsets.top, 0)
        let js = "window.DnevnikNative && window.DnevnikNative.setSafeTop && window.DnevnikNative.setSafeTop(\(top));"
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    /// Прячет экран запуска, когда страница реально отрисована (или по фолбэку).
    private func completeLaunch() {
        launchFallback?.cancel()
        launchFallback = nil
        guard !launchCompleted else { return }
        launchCompleted = true
        LaunchAnimationView.complete(in: view.window)
    }

    /// Страховка: если страница так и не прислала `ready`, экран запуска всё равно
    /// плавно уходит, чтобы приложение никогда не «залипало» на анимации.
    private func scheduleLaunchFallback() {
        guard !launchCompleted else { return }
        launchFallback?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.completeLaunch()
        }
        launchFallback = work
        // запуск не дольше ~3 секунд: даже если страница молчит, экран запуска
        // начинает уходить через 2.4 с (плавное скрытие занимает ещё ~0.46 с)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: work)
    }

    // MARK: Loading helpers

    private func load(_ url: URL) {
        lastRequestedURL = url
        if isOnboardingVisible { pendingReloadAfterOnboarding = false }
        errorOverlay.hide(animated: false)
        webView.load(URLRequest(url: url))
    }

    /// Dnevnik's implicit OAuth can finish on login.dnevnik.ru/oauth2/... with
    /// `#access_token=…` in the URL. Reopen our callback page with that fragment so
    /// the site validates `state` and stores the token in its own localStorage.
    private func finishOAuthInApp(_ fragment: String) {
        var part = fragment
        if part.hasPrefix("?") {
            part = "#" + String(part.dropFirst())
        } else if !part.hasPrefix("#") {
            part = "#" + part
        }
        guard let target = URL(string: "callback.html" + part, relativeTo: SitePolicy.startURL)?.absoluteURL else { return }
        load(target)
    }

    private func setProgressVisible(_ visible: Bool) {
        progressBar.alpha = visible ? 1 : 0
        if !visible {
            progressBar.setProgress(0, animated: false)
        }
    }

    private func retryAfterFailure() {
        let target = lastFailedURL ?? SitePolicy.startURL
        errorOverlay.hide(animated: false)
        load(target)
    }

    /// A notification tap that launched the app arrives before the web view exists,
    /// so `AppDelegate` parks the link and the controller picks it up here.
    private func consumePendingNotificationIfNeeded() {
        guard let appDelegate = UIApplication.shared.delegate as? AppDelegate,
              let target = appDelegate.consumePendingNotificationTarget() else { return }
        openNotificationURL(target)
    }

    /// Handles a tap on a grade notification: `url` is relative to the diary
    /// (for example `index.html?mark=5&subject=...`).
    func openNotificationURL(_ urlString: String?) {
        guard let urlString = urlString, !urlString.isEmpty else { return }
        guard let url = URL(string: urlString, relativeTo: SitePolicy.startURL)?.absoluteURL else { return }

        if SitePolicy.isInternal(url) {
            load(url)
        } else {
            openExternally(url)
        }
    }

    /// Opens links that are not part of the diary in Safari or the matching app
    /// (Telegram `t.me` links, homework links, `mailto:` and so on).
    /// `UIApplication.open` does not require `canOpenURL` or `LSApplicationQueriesSchemes`.
    private func openExternally(_ url: URL) {
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }

    // MARK: Theme

    private func applyTheme(isDark: Bool, backgroundColor: UIColor?) {
        isDarkTheme = isDark
        overrideUserInterfaceStyle = isDark ? .dark : .light

        let fallback = isDark ? SitePolicy.darkBackground : SitePolicy.lightBackground
        let color = backgroundColor ?? fallback
        view.backgroundColor = color
        webView.underPageBackgroundColor = color
        errorOverlay.backgroundColor = color

        setNeedsStatusBarAppearanceUpdate()
    }

    // MARK: Error screen

    private func presentLoadError(for error: Error) {
        let nsError = error as NSError
        let code = URLError.Code(rawValue: nsError.code)
        let isURLError = nsError.domain == NSURLErrorDomain

        // Cancelled / replaced navigations (redirects, downloads, policy changes) are not failures.
        if isURLError && code == .cancelled { return }
        if nsError.domain == "WebKitErrorDomain" && nsError.code == 102 { return }

        lastFailedURL = lastRequestedURL
        // Пока идёт онбординг первого запуска, ошибку не показываем поверх сторис:
        // запоминаем сбой и повторим загрузку на следующем шаге или после закрытия.
        if isOnboardingVisible || !OnboardingStore.isDone {
            pendingReloadAfterOnboarding = true
            return
        }
        completeLaunch()

        let offlineCodes: [URLError.Code] = [
            .notConnectedToInternet,
            .networkConnectionLost,
            .timedOut,
            .cannotFindHost,
            .cannotConnectToHost,
            .dnsLookupFailed,
            .internationalRoamingOff,
            .dataNotAllowed,
        ]
        let isOffline = isURLError && offlineCodes.contains(code)

        if isOffline {
            errorOverlay.show(
                title: "Нет подключения",
                message: "Проверьте подключение к интернету и попробуйте ещё раз.",
                animated: true
            )
        } else {
            errorOverlay.show(
                title: "Не удалось открыть страницу",
                message: "Попробуйте ещё раз. Если ошибка повторяется, проверьте соединение.",
                animated: true
            )
        }
    }

    // MARK: Popups (VK ID / Mail.ru sign-in)

    private func presentPopup(_ popup: PopupViewController) {
        Haptics.popupOpen()
        popup.onClose = { [weak self] in
            self?.dismissPopup(animated: true)
        }
        popup.onClosed = { [weak self, weak popup] in
            guard let self = self, let popup = popup, self.popupController === popup else { return }
            self.popupController = nil
            self.popupNavigation = nil
        }
        popup.onOpenExternal = { [weak self] url in
            self?.openExternally(url)
        }

        let navigation = UINavigationController(rootViewController: popup)
        navigation.modalPresentationStyle = .pageSheet
        navigation.overrideUserInterfaceStyle = isDarkTheme ? .dark : .light
        popup.backgroundColor = isDarkTheme ? SitePolicy.darkBackground : SitePolicy.lightBackground

        popupController = popup
        popupNavigation = navigation

        if let presented = presentedViewController {
            presented.dismiss(animated: false) { [weak self] in
                guard let self = self, self.popupController === popup else { return }
                self.present(navigation, animated: true)
            }
        } else {
            present(navigation, animated: true)
        }
    }

    private func dismissPopup(animated: Bool) {
        popupNavigation?.dismiss(animated: animated, completion: nil)
    }
}

// MARK: - WKNavigationDelegate

extension WebViewController: WKNavigationDelegate {

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        progressBar.setProgress(0.05, animated: false)
        progressBar.alpha = 1
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        lastFailedURL = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        progressBar.setProgress(1, animated: false)
        setProgressVisible(false)
        errorOverlay.hide(animated: true)
        pushSafeAreaInsets()
        // Экран запуска убирается по `ready` из JS; фолбэк — если страница молчит.
        scheduleLaunchFallback()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        setProgressVisible(false)
        presentLoadError(for: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        setProgressVisible(false)
        presentLoadError(for: error)
    }

    /// iOS sometimes kills the web content process under memory pressure; reloading
    /// brings the diary back instead of leaving a blank screen.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        setProgressVisible(false)
        if webView.url != nil {
            webView.reload()
        } else {
            load(SitePolicy.startURL)
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""

        if SitePolicy.isPassThroughScheme(scheme) {
            decisionHandler(.allow)
            return
        }

        // Frames inside the page (VK ID widget, ESIA, captcha) are left alone.
        if let targetFrame = navigationAction.targetFrame, !targetFrame.isMainFrame {
            decisionHandler(.allow)
            return
        }

        if scheme == "http" || scheme == "https" {
            if SitePolicy.isInternal(url) {
                lastRequestedURL = url
                decisionHandler(.allow)
            } else {
                openExternally(url)
                decisionHandler(.cancel)
            }
        } else {
            openExternally(url)
            decisionHandler(.cancel)
        }
    }
}

// MARK: - WKUIDelegate

extension WebViewController: WKUIDelegate {

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let url = navigationAction.request.url else { return nil }
        let scheme = url.scheme?.lowercased() ?? ""

        // `target="_blank"` links in the diary itself: diary pages stay in the main
        // web view, everything else (Telegram, homework links) opens in
        // Safari / the matching app. Links clicked inside a frame (the VK ID widget)
        // and `window.open(...)` calls are handled below as popups.
        if navigationAction.navigationType == .linkActivated, navigationAction.sourceFrame.isMainFrame {
            if scheme == "http" || scheme == "https", SitePolicy.isInternal(url) {
                load(url)
            } else {
                openExternally(url)
            }
            return nil
        }

        if scheme == "http" || scheme == "https" {
            guard SitePolicy.isInternal(url) else {
                openExternally(url)
                return nil
            }
        } else if !SitePolicy.isPassThroughScheme(scheme) {
            openExternally(url)
            return nil
        }

        // `window.open(...)` from the VK ID / Mail.ru SDK. Returning a real child
        // WKWebView created with WebKit's configuration keeps `window.opener` alive,
        // so the SDK can hand the authorization code back to the page.
        let popup = PopupViewController(configuration: configuration)
        presentPopup(popup)
        return popup.webView
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "ОК", style: .default) { _ in completionHandler() })
        presentJavaScriptDialog(alert, fallback: completionHandler)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "ОК", style: .default) { _ in completionHandler(true) })
        presentJavaScriptDialog(alert, fallback: { completionHandler(false) })
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        let alert = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
        alert.addTextField { field in
            field.text = defaultText
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "ОК", style: .default) { [weak alert] _ in
            completionHandler(alert?.textFields?.first?.text)
        })
        presentJavaScriptDialog(alert, fallback: { completionHandler(nil) })
    }

    /// Разрешение камеры/микрофона для страниц самого дневника (съёмка фото и
    /// запись видео/голосовых в чате); чужим origin — отказ.
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping (WKPermissionDecision) -> Void
    ) {
        if let url = URL(string: "\(origin.protocol)://\(origin.host)"), SitePolicy.isInternal(url) {
            decisionHandler(.grant)
        } else {
            decisionHandler(.deny)
        }
    }

    private func presentJavaScriptDialog(_ alert: UIAlertController, fallback: @escaping () -> Void) {
        guard presentedViewController == nil else {
            fallback()
            return
        }
        present(alert, animated: true)
    }
}

// MARK: - ErrorOverlayView

/// Full-screen offline / load-failure screen with a retry button.
private final class ErrorOverlayView: UIView {
    var onRetry: (() -> Void)?

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let retryButton = UIButton(configuration: .filled())

    override init(frame: CGRect) {
        super.init(frame: frame)
        setUp()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    func show(title: String, message: String, animated: Bool) {
        titleLabel.text = title
        messageLabel.text = message
        guard isHidden else { return }
        isHidden = false
        if animated {
            UIView.animate(withDuration: 0.2) { self.alpha = 1 }
        } else {
            alpha = 1
        }
    }

    func hide(animated: Bool) {
        guard !isHidden else { return }
        if animated {
            UIView.animate(
                withDuration: 0.2,
                animations: { self.alpha = 0 },
                completion: { _ in self.isHidden = true }
            )
        } else {
            alpha = 0
            isHidden = true
        }
    }

    private func setUp() {
        backgroundColor = SitePolicy.lightBackground

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.image = UIImage(systemName: "wifi.exclamationmark")
        iconView.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 44, weight: .regular)
        iconView.tintColor = .secondaryLabel
        iconView.contentMode = .scaleAspectFit

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0

        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        messageLabel.font = .systemFont(ofSize: 15, weight: .regular)
        messageLabel.textColor = .secondaryLabel
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0

        retryButton.translatesAutoresizingMaskIntoConstraints = false
        var configuration = UIButton.Configuration.filled()
        configuration.title = "Повторить"
        configuration.baseBackgroundColor = SitePolicy.accentColor
        configuration.cornerStyle = .large
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 28, bottom: 12, trailing: 28)
        retryButton.configuration = configuration
        retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [iconView, titleLabel, messageLabel, retryButton])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.setCustomSpacing(18, after: messageLabel)
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -32),
            messageLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 320),
        ])
    }

    @objc private func retryTapped() {
        onRetry?()
    }
}

// MARK: - LockOverlayView

/// Экран блокировки при запуске: непрозрачно закрывает приложение, пока
/// Face ID / Touch ID (или код-пароль устройства) не подтвердят личность.
private final class LockOverlayView: UIView {
    var onUnlock: (() -> Void)?

    private let iconHost = LockIconHost(frame: .zero)
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let unlockButton = UIButton(configuration: .filled())
    private let hintLabel = UILabel()
    private var biometry: LABiometryType = .none

    private static let background = UIColor { traits in
        traits.userInterfaceStyle == .dark ? SitePolicy.darkBackground : SitePolicy.lightBackground
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setUp()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setUp()
    }

    func show() {
        guard isHidden else { return }
        isHidden = false
        alpha = 0
        UIView.animate(withDuration: 0.22) { self.alpha = 1 }
    }

    func hide() {
        guard !isHidden else { return }
        UIView.animate(
            withDuration: 0.24,
            animations: { self.alpha = 0 },
            completion: { _ in self.isHidden = true }
        )
    }

    func setBiometry(_ type: LABiometryType) {
        biometry = type
        let symbol: String
        switch type {
        case .faceID:
            symbol = "faceid"
        case .touchID:
            symbol = "touchid"
        default:
            symbol = "lock.fill"
        }
        let config = UIImage.SymbolConfiguration(pointSize: 40, weight: .regular)
        iconView.image = UIImage(systemName: symbol, withConfiguration: config) ?? UIImage(systemName: "lock.fill", withConfiguration: config)

        let buttonSymbol = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        unlockButton.configuration?.image = UIImage(systemName: symbol, withConfiguration: buttonSymbol)
        unlockButton.configuration?.title = type == .none ? "Ввести код-пароль" : "Разблокировать"
    }

    func setBusy(_ busy: Bool) {
        unlockButton.configuration?.showsActivityIndicator = busy
        unlockButton.isEnabled = !busy
    }

    func setMessage(_ text: String) {
        hintLabel.text = text
        hintLabel.isHidden = text.isEmpty
    }

    func resetMessage() {
        setMessage("")
    }

    private func setUp() {
        backgroundColor = Self.background
        accessibilityViewIsModal = true

        iconHost.translatesAutoresizingMaskIntoConstraints = false
        iconHost.layer.cornerRadius = 28
        iconHost.layer.cornerCurve = .continuous
        iconHost.clipsToBounds = true

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.tintColor = .white
        iconView.contentMode = .scaleAspectFit
        iconHost.addSubview(iconView)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = "Дневник заблокирован"
        titleLabel.font = .systemFont(ofSize: 22, weight: .bold)
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0

        messageLabel.translatesAutoresizingMaskIntoConstraints = false
        messageLabel.text = "Подтвердите личность с помощью Face ID или кода-пароля устройства"
        messageLabel.font = .systemFont(ofSize: 15, weight: .regular)
        messageLabel.textColor = .secondaryLabel
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0

        var configuration = UIButton.Configuration.filled()
        configuration.title = "Разблокировать"
        configuration.image = UIImage(systemName: "faceid")
        configuration.imagePadding = 8
        configuration.baseBackgroundColor = SitePolicy.accentColor
        configuration.baseForegroundColor = .white
        configuration.cornerStyle = .large
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 28, bottom: 12, trailing: 28)
        unlockButton.translatesAutoresizingMaskIntoConstraints = false
        unlockButton.configuration = configuration
        unlockButton.addTarget(self, action: #selector(unlockTapped), for: .touchUpInside)

        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        hintLabel.font = .systemFont(ofSize: 13.5, weight: .medium)
        hintLabel.textColor = .secondaryLabel
        hintLabel.textAlignment = .center
        hintLabel.numberOfLines = 0
        hintLabel.isHidden = true

        let stack = UIStackView(arrangedSubviews: [iconHost, titleLabel, messageLabel, unlockButton, hintLabel])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.setCustomSpacing(20, after: iconHost)
        stack.setCustomSpacing(20, after: messageLabel)
        addSubview(stack)

        NSLayoutConstraint.activate([
            iconHost.widthAnchor.constraint(equalToConstant: 92),
            iconHost.heightAnchor.constraint(equalToConstant: 92),
            iconView.centerXAnchor.constraint(equalTo: iconHost.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: iconHost.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 44),
            iconView.heightAnchor.constraint(equalToConstant: 44),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -32),
            messageLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 300),
            hintLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 300),
        ])
    }

    @objc private func unlockTapped() {
        onUnlock?()
    }
}

/// Плашка с иконкой замка / Face ID: спокойная заливка акцентом без градиента.
private final class LockIconHost: UIView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        backgroundColor = SitePolicy.accentColor
        layer.cornerRadius = 28
        layer.cornerCurve = .continuous
    }
}
