import UIKit
import UserNotifications
import WebKit

/// Receives messages from the JavaScript injected by `documentStartScript`.
///
/// Registered through `addScriptMessageHandler(_:contentWorld:name:)`, so every
/// `postMessage(...)` call from the page returns a Promise that resolves with the
/// native reply. The bridge is owned by the view controller (not by WebKit), which
/// keeps the old `WKUserContentController` retain cycle out of the app.
final class NativeBridge: NSObject, WKScriptMessageHandlerWithReply {
    static let messageName = "dnevnikNative"

    /// Called on the main thread whenever the site switches between light and dark.
    var onThemeChange: ((_ isDark: Bool, _ backgroundColor: UIColor?) -> Void)?

    /// Called when Dnevnik's implicit OAuth finishes with `#access_token=…`
    /// (for example on login.dnevnik.ru/oauth2/Authorization/Result).
    var onOAuthToken: ((_ fragment: String) -> Void)?

    /// Called when the page reports that the first screen is painted (`ready`),
    /// so the native launch animation can gracefully fade away.
    var onReady: (() -> Void)?

    /// Called when the page sends today's timetable (`schedule`): an object with
    /// `lessons` (emoji, subject, lesson number, teacher, room, weighted average,
    /// start/end timestamps). Used by the Dynamic Island / Live Activity controller.
    var onSchedule: ((Any) -> Void)?

    /// Скрытый жест админки (только IPA): ровно 15 тапов по имени в приветствии
    /// на главной. Сайт сам панель не показывает и о ней не знает.
    var onAdminTap: (() -> Void)?

    /// The web view that hosts the diary itself. Sign-in popups share the same
    /// content controller (and therefore this bridge), but their pages must not
    /// drive the theme of the main screen.
    weak var mainWebView: WKWebView?

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage,
        replyHandler: @escaping (Any?, String?) -> Void
    ) {
        guard message.webView === mainWebView else {
            replyHandler(nil, "Ignored")
            return
        }
        guard let body = message.body as? [String: Any], let action = body["action"] as? String else {
            replyHandler(nil, "Unsupported message")
            return
        }

        switch action {
        case "notificationPermission":
            NativeNotifications.currentStatus { status in
                replyHandler(status, nil)
            }

        case "requestNotificationPermission":
            NativeNotifications.request { status in
                replyHandler(status, nil)
            }

        case "notify":
            NativeNotifications.deliver(
                title: body["title"] as? String ?? "Дневник",
                body: body["body"] as? String ?? "",
                tag: body["tag"] as? String ?? "",
                url: body["url"] as? String ?? "index.html"
            )
            replyHandler(true, nil)

        case "oauthToken":
            let fragment = body["fragment"] as? String ?? ""
            guard !fragment.isEmpty else {
                replyHandler(nil, "Empty OAuth fragment")
                return
            }
            DispatchQueue.main.async { [weak self] in
                self?.onOAuthToken?(fragment)
            }
            replyHandler(true, nil)

        case "theme":
            let isDark = body["dark"] as? Bool ?? false
            let color = (body["color"] as? String).flatMap { UIColor(hexString: $0) }
            DispatchQueue.main.async { [weak self] in
                self?.onThemeChange?(isDark, color)
            }
            replyHandler(nil, nil)

        case "haptic":
            let kind = body["type"] as? String ?? body["kind"] as? String ?? "popup"
            DispatchQueue.main.async {
                Haptics.trigger(kind)
            }
            replyHandler(nil, nil)

        case "ready":
            DispatchQueue.main.async { [weak self] in
                self?.onReady?()
            }
            replyHandler(true, nil)

        case "schedule":
            // Расписание на сегодня для Dynamic Island / Live Activity: принимаем
            // и готовый объект (`payload`), и JSON-строку.
            let raw = body["payload"] ?? body["json"] ?? ""
            DispatchQueue.main.async { [weak self] in
                self?.onSchedule?(raw)
            }
            replyHandler(true, nil)

        case "adminTap":
            DispatchQueue.main.async { [weak self] in
                self?.onAdminTap?()
            }
            replyHandler(true, nil)

        default:
            replyHandler(nil, "Unknown action: \(action)")
        }
    }

    /// Injected at document start, main frame only.
    ///
    /// 1. WKWebView has no Web Notification API and no Web Push. The site only needs
    ///    `Notification.permission`, `Notification.requestPermission()` and a way to
    ///    show a notification, so a small bridge is enough to make its "Уведомления о
    ///    новых оценках" feature work with real iOS notifications.
    /// 2. `ServiceWorkerRegistration.showNotification` is routed through the same bridge.
    /// 3. If a WKWebView build exposes no `navigator.serviceWorker` at all, a minimal
    ///    stand-in is provided so the site's notification helper keeps working.
    /// 4. Theme changes (`data-theme` / `meta[name=theme-color]`) are reported so the
    ///    status bar, background and native UI follow the site's light/dark theme.
    /// 5. `window.DnevnikNative.haptic('popup')` plays a subtle native haptic when the
    ///    site opens a popup / mini-window (grade distribution, subject marks, prompts).
    /// 6. `window.DnevnikNative.setSchedule(json)` sends today's timetable (subject,
    ///    emoji, lesson number, teacher, room, weighted average) for Dynamic Island.
    ///
    /// Every step is wrapped in try/catch: the page can never break because of the bridge.
    static let documentStartScript = """
    (function () {
      'use strict';
      try {
        if (window.__dnevnikBridgeInstalled) return;
        window.__dnevnikBridgeInstalled = true;

        var root = document.documentElement;
        if (root && root.dataset) root.dataset.dnevnikApp = 'ios';

        var native = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.dnevnikNative;
        if (!native || typeof native.postMessage !== 'function') return;

        function send(payload) {
          try {
            var result = native.postMessage(payload);
            if (result && typeof result.then === 'function') return result;
          } catch (err) { /* native side is unavailable */ }
          return Promise.resolve(null);
        }

        // Native helpers for the site: haptic feedback for popups/mini-windows,
        // a flag so the page can tell it runs inside the iOS app, `ready` so the
        // native launch animation only fades after the first screen is painted,
        // and `setSafeTop` which injects the status-bar / Dynamic Island height.
        try {
          var safeTop = 0;
          function applySafeTop(px) {
            var value = Number(px);
            if (!isFinite(value) || value < 0) value = 0;
            safeTop = value;
            try {
              if (window.DnevnikNative) window.DnevnikNative.safeTop = value;
              if (root && root.style) root.style.setProperty('--dn-safe-top', value + 'px');
            } catch (err) {}
          }
          window.DnevnikNative = {
            isApp: true,
            safeTop: 0,
            haptic: function (kind) {
              send({ action: 'haptic', type: String(kind || 'popup') });
            },
            ready: function () {
              send({ action: 'ready' });
            },
            // Расписание на сегодня для Dynamic Island / Live Activity (см. DN.live в core.js).
            setSchedule: function (json) {
              try {
                var payload = typeof json === 'string' ? JSON.parse(json) : json;
                if (!payload || typeof payload !== 'object') return Promise.resolve(null);
                return send({ action: 'schedule', payload: payload });
              } catch (err) {
                return Promise.resolve(null);
              }
            },
            setSafeTop: applySafeTop
          };
        } catch (err) {}

        // 0. Dnevnik OAuth capture. The implicit flow finishes either on our own
        // callback (redirect_uri) or on login.dnevnik.ru/oauth2/... with
        // access_token=... in the URL. In the second case hand the fragment to
        // native, which reopens our callback.html with it so the site can store
        // the token and finish sign-in inside the app.
        (function () {
          try {
            var host = String(location.hostname || '').toLowerCase();
            if (host !== 'dnevnik.ru' && host.slice(-11) !== '.dnevnik.ru') return;
            var sent = '';
            function grabOAuthToken() {
              var hash = String(location.hash || '');
              var search = String(location.search || '');
              var fragment = '';
              if (hash.indexOf('access_token=') >= 0) fragment = hash;
              else if (search.indexOf('access_token=') >= 0) {
                fragment = '#' + (search.charAt(0) === '?' ? search.slice(1) : search);
              }
              if (!fragment || fragment === sent) return;
              sent = fragment;
              send({ action: 'oauthToken', fragment: fragment });
            }
            grabOAuthToken();
            window.addEventListener('hashchange', grabOAuthToken);
          } catch (err) { /* never break the page */ }
        })();

        function normalizeStatus(value) {
          return value === 'granted' || value === 'denied' ? value : 'default';
        }

        function targetURL(options) {
          try {
            if (options && typeof options === 'object' && options.data && options.data.url) return String(options.data.url);
          } catch (err) { /* ignore */ }
          return 'index.html';
        }

        function notifyNative(title, options) {
          options = options || {};
          send({
            action: 'notify',
            title: title == null ? 'Дневник' : String(title),
            body: options.body == null ? '' : String(options.body),
            tag: options.tag == null ? 'dn-mark' : String(options.tag),
            url: targetURL(options)
          });
        }

        // 1. Web Notifications polyfill backed by UNUserNotificationCenter.
        if (!('Notification' in window)) {
          var permission = 'default';

          var NativeNotification = function (title, options) {
            if (!(this instanceof NativeNotification)) {
              throw new TypeError("Failed to construct 'Notification': Please use the 'new' operator.");
            }
            options = options || {};
            this.title = title == null ? '' : String(title);
            this.body = options.body == null ? '' : String(options.body);
            this.tag = options.tag == null ? '' : String(options.tag);
            this.icon = options.icon ? String(options.icon) : '';
            this.data = options.data === undefined ? null : options.data;
            this.onclick = null;
            this.onclose = null;
            this.onerror = null;
            this.onshow = null;
            if (permission === 'denied') {
              throw new TypeError("Failed to construct 'Notification': Permission denied");
            }
            notifyNative(this.title, options);
            var self = this;
            setTimeout(function () {
              if (typeof self.onshow === 'function') { try { self.onshow({}); } catch (err) {} }
            }, 0);
          };
          NativeNotification.prototype.close = function () {
            if (typeof this.onclose === 'function') { try { this.onclose({}); } catch (err) {} }
          };
          Object.defineProperty(NativeNotification, 'permission', {
            configurable: true,
            get: function () { return permission; }
          });
          NativeNotification.requestPermission = function (callback) {
            return new Promise(function (resolve) {
              send({ action: 'requestNotificationPermission' }).then(function (result) {
                permission = normalizeStatus(result);
                if (typeof callback === 'function') { try { callback(permission); } catch (err) {} }
                resolve(permission);
              });
            });
          };
          try {
            Object.defineProperty(window, 'Notification', {
              configurable: true,
              writable: true,
              value: NativeNotification
            });
          } catch (err) {}

          send({ action: 'notificationPermission' }).then(function (result) {
            permission = normalizeStatus(result);
          });
        }

        // 2. The site calls reg.showNotification(...) first; send those to the native side too.
        try {
          if (window.ServiceWorkerRegistration && ServiceWorkerRegistration.prototype) {
            Object.defineProperty(ServiceWorkerRegistration.prototype, 'showNotification', {
              configurable: true,
              writable: true,
              value: function (title, options) {
                notifyNative(title, options);
                return Promise.resolve();
              }
            });
          }
        } catch (err) {}

        // 3. Stand-in for WKWebView builds without ServiceWorkerContainer.
        try {
          if (!('serviceWorker' in navigator)) {
            var registration = {
              scope: location.origin + '/',
              active: null,
              installing: null,
              waiting: null,
              showNotification: function (title, options) { notifyNative(title, options); return Promise.resolve(); },
              getNotifications: function () { return Promise.resolve([]); },
              update: function () { return Promise.resolve(); },
              unregister: function () { return Promise.resolve(true); },
              addEventListener: function () {},
              removeEventListener: function () {}
            };
            var container = {
              controller: null,
              ready: Promise.resolve(registration),
              register: function () { return Promise.resolve(registration); },
              getRegistration: function () { return Promise.resolve(registration); },
              getRegistrations: function () { return Promise.resolve([registration]); },
              addEventListener: function () {},
              removeEventListener: function () {},
              startMessages: function () {}
            };
            Object.defineProperty(Navigator.prototype, 'serviceWorker', {
              configurable: true,
              get: function () { return container; }
            });
          }
        } catch (err) {}

        // 4. Theme sync: status bar style, page background, error screen colours.
        var lastThemeKey = '';
        function reportTheme() {
          try {
            var dark = !!(root && root.getAttribute('data-theme') === 'dark');
            var meta = document.querySelector('meta[name="theme-color"]');
            var color = meta ? String(meta.getAttribute('content') || '') : '';
            var key = (dark ? 'dark' : 'light') + '|' + color;
            if (key === lastThemeKey) return;
            lastThemeKey = key;
            send({ action: 'theme', dark: dark, color: color });
          } catch (err) {}
        }
        function watchTheme() {
          reportTheme();
          if (!window.MutationObserver) return;
          try {
            if (root) {
              new MutationObserver(reportTheme).observe(root, { attributes: true, attributeFilter: ['data-theme', 'data-palette'] });
            }
            var meta = document.querySelector('meta[name="theme-color"]');
            if (meta) {
              new MutationObserver(reportTheme).observe(meta, { attributes: true, attributeFilter: ['content'] });
            }
          } catch (err) {}
        }
        if (document.readyState === 'loading') {
          document.addEventListener('DOMContentLoaded', watchTheme, { once: true });
        } else {
          watchTheme();
        }

        // 5. Скрытая IPA-админка: ровно 15 быстрых тапов по фамилии в приветствии
        //    на главной («Добрый день, Кирилл О»). Считаем только тапы по
        //    `.hero__name`; пауза дольше 1.4 с сбрасывает счётчик.
        (function () {
          try {
            var taps = 0;
            var timer = 0;
            function heroName(event) {
              var el = event && event.target;
              if (el && el.nodeType === 3) el = el.parentElement;
              if (!el || typeof el.closest !== 'function') return null;
              return el.closest('.hero__name');
            }
            document.addEventListener('click', function (event) {
              try {
                if (!heroName(event)) return;
                taps += 1;
                if (timer) clearTimeout(timer);
                timer = setTimeout(function () { taps = 0; timer = 0; }, 1400);
                if (taps >= 15) {
                  taps = 0;
                  if (timer) { clearTimeout(timer); timer = 0; }
                  send({ action: 'adminTap' });
                }
              } catch (err) {}
            }, true);
          } catch (err) {}
        })();
      } catch (err) { /* never break the page */ }
    })();
    """
}

/// Thin wrapper around `UNUserNotificationCenter` used by the JavaScript bridge and `AppDelegate`.
enum NativeNotifications {

    /// Mirrors the browser values: `granted`, `denied`, `default`.
    static func currentStatus(_ completion: @escaping (String) -> Void) {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let status: String
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                status = "granted"
            case .denied:
                status = "denied"
            case .notDetermined:
                status = "default"
            @unknown default:
                status = "default"
            }
            DispatchQueue.main.async { completion(status) }
        }
    }

    static func request(_ completion: @escaping (String) -> Void) {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            if granted {
                DispatchQueue.main.async { completion("granted") }
            } else {
                currentStatus(completion)
            }
        }
    }

    /// Delivers a local notification immediately. Tapping it opens `url` relative to the diary.
    static func deliver(title: String, body: String, tag: String, url: String) {
        let content = UNMutableNotificationContent()
        content.title = title.isEmpty ? "Дневник" : title
        content.body = body
        content.sound = .default
        content.threadIdentifier = tag.isEmpty ? "dnevnik" : tag
        content.userInfo = ["url": url.isEmpty ? "index.html" : url]

        let request = UNNotificationRequest(
            identifier: "dnevnik-\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }
}
