import UIKit

/// Single source of truth for what stays inside the app and what opens in Safari / another app.
enum SitePolicy {
    static let startURL = URL(string: "https://dnevnik.gymcontrol.workers.dev/")!

    /// The diary itself plus every host its sign-in flows pass through.
    /// Everything else (homework links, Telegram `t.me` links) opens outside.
    static let allowedHosts: [String] = [
        "dnevnik.gymcontrol.workers.dev",
        "dnevnic.pages.dev", // короткий адрес-алиас (Cloudflare Pages → Worker)
        "dnevnik.ru",       // login.dnevnik.ru, api.dnevnik.ru, ESIA redirect
        "vk.com",           // VK ID / Mail.ru sign-in popup
        "vk.ru",
        "mail.ru",
        "gosuslugi.ru",     // ESIA
    ]

    static let lightBackground = UIColor(red: 234.0 / 255.0, green: 240.0 / 255.0, blue: 251.0 / 255.0, alpha: 1)
    static let darkBackground = UIColor(red: 6.0 / 255.0, green: 10.0 / 255.0, blue: 18.0 / 255.0, alpha: 1)
    static let accentColor = UIColor(red: 63.0 / 255.0, green: 109.0 / 255.0, blue: 246.0 / 255.0, alpha: 1)

    /// `true` for pages that belong to the diary or to one of its sign-in providers.
    static func isInternal(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return false }
        let host = url.host?.lowercased() ?? ""
        guard !host.isEmpty else { return false }
        return allowedHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    /// Schemes WebKit handles by itself (inline frames, blobs, generated documents).
    static func isPassThroughScheme(_ scheme: String) -> Bool {
        scheme == "about" || scheme == "blob" || scheme == "data" || scheme == "javascript"
    }
}

extension UIColor {
    /// Parses `#rrggbb` or `#rrggbbaa` (with or without the leading `#`).
    convenience init?(hexString: String) {
        var text = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6 || text.count == 8, let value = UInt64(text, radix: 16) else { return nil }

        if text.count == 6 {
            self.init(
                red: CGFloat((value & 0xFF0000) >> 16) / 255.0,
                green: CGFloat((value & 0x00FF00) >> 8) / 255.0,
                blue: CGFloat(value & 0x0000FF) / 255.0,
                alpha: 1
            )
        } else {
            self.init(
                red: CGFloat((value & 0xFF000000) >> 24) / 255.0,
                green: CGFloat((value & 0x00FF0000) >> 16) / 255.0,
                blue: CGFloat((value & 0x0000FF00) >> 8) / 255.0,
                alpha: CGFloat(value & 0x000000FF) / 255.0
            )
        }
    }
}
