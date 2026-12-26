import UIKit
import WebKit

final class WebViewController: UIViewController {

    // MARK: Dependencies & state

    private let bridge = NativeBridge()
    private var webView: WKWebView!
    private let progressBar = UIProgressView(progressViewStyle: .bar)
    private let errorOverlay = ErrorOverlayView(frame: .zero)
    private let refreshControl = UIRefreshControl()

    private var progressObservation: NSKeyValueObservation?
    private var popupController: PopupViewController?
    private var popupNavigation: UINavigationController?

    private var lastRequestedURL: URL = SitePolicy.startURL
    private var lastFailedURL: URL?
    private var isDarkTheme = false
    private var launchCompleted = false
    private var launchFallback: DispatchWorkItem?

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()

        view.backgroundColor = SitePolicy.lightBackground
        configureWebView()
        configureProgressBar()
        configureErrorOverlay()

        lastRequestedURL = SitePolicy.startURL
        webView.load(URLRequest(url: SitePolicy.startURL))
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        isDarkTheme ? .lightContent : .darkContent
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        consumePendingNotificationIfNeeded()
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
        contentController.addUserScript(
            WKUserScript(
                source: NativeBridge.documentStartScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: true
            )
        )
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
        webView.scrollView.refreshControl = refreshControl
        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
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

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
            let value = Float(webView.estimatedProgress)
            DispatchQueue.main.async {
                self?.progressBar.setProgress(value, animated: true)
            }
        }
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0, execute: work)
    }

    // MARK: Loading helpers

    private func load(_ url: URL) {
        lastRequestedURL = url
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

    @objc private func handleRefresh() {
        if webView.url != nil {
            webView.reload()
        } else {
            load(SitePolicy.startURL)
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

        completeLaunch()
        lastFailedURL = lastRequestedURL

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
        refreshControl.endRefreshing()
        errorOverlay.hide(animated: true)
        pushSafeAreaInsets()
        // Экран запуска убирается по `ready` из JS; фолбэк — если страница молчит.
        scheduleLaunchFallback()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        setProgressVisible(false)
        refreshControl.endRefreshing()
        presentLoadError(for: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        setProgressVisible(false)
        refreshControl.endRefreshing()
        presentLoadError(for: error)
    }

    /// iOS sometimes kills the web content process under memory pressure; reloading
    /// brings the diary back instead of leaving a blank screen.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        setProgressVisible(false)
        refreshControl.endRefreshing()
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
