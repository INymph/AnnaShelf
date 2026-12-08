import Foundation
import WebKit

/// Cookie 仓库：把 WKWebView 里的 DDoS-Guard 通过结果、以及登录拿到的 `aa_*` 会话，
/// 统一灌进 `HTTPCookieStorage.shared`，之后所有请求都走 URLSession。
final class CookieJar {

    static let shared = CookieJar()

    private let lock = NSLock()
    private var mirrorHost: String = Mirror.gl.rawValue

    func setMirror(_ mirror: Mirror) {
        lock.lock(); defer { lock.unlock() }
        mirrorHost = mirror.rawValue
    }

    var currentMirrorHost: String {
        lock.lock(); defer { lock.unlock() }
        return mirrorHost
    }

    /// 该站点的所有 cookie（含 aa_ 会话）
    func cookies() -> [HTTPCookie] {
        let storage = HTTPCookieStorage.shared
        let all = storage.cookies ?? []
        return all.filter { $0.domain.contains("annas-archive") }
    }

    /// 拼 Cookie 头
    func header() -> String? {
        let list = cookies()
        guard !list.isEmpty else { return nil }
        return list.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    func hasSession() -> Bool {
        cookies().contains { $0.name.hasPrefix("aa_") && !$0.value.isEmpty }
    }

    func sessionNames() -> [String] {
        cookies().filter { $0.name.hasPrefix("aa_") }.map(\.name)
    }

    func inject(_ cookies: [HTTPCookie]) {
        let storage = HTTPCookieStorage.shared
        for c in cookies where c.domain.contains("annas-archive") {
            storage.setCookie(c)
        }
    }

    /// 从 WebView 的 cookie store 拷一份到 HTTPCookieStorage
    static func harvest(from store: WKWebsiteDataStore, completion: (([HTTPCookie]) -> Void)? = nil) {
        store.httpCookieStore.getAllCookies { list in
            let kept = list.filter { $0.domain.contains("annas-archive") }
            CookieJar.shared.inject(kept)
            if Thread.isMainThread {
                completion?(kept)
            } else {
                DispatchQueue.main.async { completion?(kept) }
            }
        }
    }

    func clear() {
        let storage = HTTPCookieStorage.shared
        for c in cookies() { storage.deleteCookie(c) }
    }

    /// 给 URLRequest 打上浏览器外衣 + cookie
    func decorate(_ request: inout URLRequest) {
        var ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_2 like Mac OS X) "
        ua += "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Mobile/15E148 Safari/604.1"
        request.setValue(ua, forHTTPHeaderField: "User-Agent")
        request.setValue("text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8",
                         forHTTPHeaderField: "Accept")
        request.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        if let h = header() {
            request.setValue(h, forHTTPHeaderField: "Cookie")
        }
    }
}
