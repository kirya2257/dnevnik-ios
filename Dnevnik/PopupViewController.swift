import UIKit
import WebKit

final class PopupViewController: UIViewController {
    let webView: WKWebView

    /// Background of the popup chrome, matched to the diary's current theme.
    var backgroundColor: UIColor = SitePolicy.lightBackground

    /// Called when the page closes the popup itself (`window.close()`).
    var onClose: (() -> Void)?
    /// Called once the popup has actually been dismissed (button, swipe down or `window.close()`).
    var onClosed: (() -> Void)?
    /// Called for links that must leave the app.
    var onOpenExternal: ((URL) -> Void)?

    private let progressBar = UIProgressView(progressViewStyle: .bar)
    private var progressObservation: NSKeyValueObservation?

    init(configuration: WKWebViewConfiguration) {
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init(nibName: nil, bundle: nil)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsLinkPreview = false
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        progressObservation?.invalidate()
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        title = "Вход"
        view.backgroundColor = backgroundColor
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "Закрыть",
            style: .plain,
            target: self,
            action: #selector(closeTapped)
        )

        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)

        progressBar.translatesAutoresizingMaskIntoConstraints = false
        progressBar.progressTintColor = SitePolicy.accentColor
        progressBar.trackTintColor = .clear
        progressBar.alpha = 0
        progressBar.isUserInteractionEnabled = false
        view.addSubview(progressBar)

        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            progressBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progressBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressBar.heightAnchor.constraint(equalToConstant: 2),
        ])

        progressObservation = webView.observe(\.estimatedProgress, options: [.new]) { [weak self] webView, _ in
            let value = Float(webView.estimatedProgress)
            DispatchQueue.main.async {
                self?.progressBar.setProgress(value, animated: true)
            }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed
            || (navigationController?.isBeingDismissed ?? false)
            || navigationController?.presentingViewController == nil {
            onClosed?()
        }
    }

    @objc private func closeTapped() {
        onClose?()
    }
}

// MARK: - WKNavigationDelegate / WKUIDelegate

extension PopupViewController: WKNavigationDelegate, WKUIDelegate {

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        progressBar.setProgress(0.05, animated: false)
        progressBar.alpha = 1
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        progressBar.setProgress(1, animated: false)
        progressBar.alpha = 0
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        progressBar.alpha = 0
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        progressBar.alpha = 0
    }

    /// `window.close()` from the OAuth callback page.
    func webViewDidClose(_ webView: WKWebView) {
        onClose?()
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

        // Frames inside the sign-in page (widgets, captcha) are left alone.
        if let targetFrame = navigationAction.targetFrame, !targetFrame.isMainFrame {
            decisionHandler(.allow)
            return
        }

        if scheme == "http" || scheme == "https" {
            if SitePolicy.isInternal(url) {
                decisionHandler(.allow)
            } else {
                onOpenExternal?(url)
                decisionHandler(.cancel)
            }
        } else {
            onOpenExternal?(url)
            decisionHandler(.cancel)
        }
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        guard let url = navigationAction.request.url else { return nil }
        let scheme = url.scheme?.lowercased() ?? ""
        if SitePolicy.isPassThroughScheme(scheme) || SitePolicy.isInternal(url) {
            webView.load(navigationAction.request)
        } else {
            onOpenExternal?(url)
        }
        return nil
    }
}
