import Foundation

enum AnnasError: LocalizedError {
    case challenge
    case http(Int)
    case badKey
    case noKey
    case parse(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .challenge:
            return "被 DDoS-Guard 拦住了。请到「设置 → 通过人机校验」里打开一次站点，或填入会员密钥。"
        case .http(let code):
            return "服务器返回 HTTP \(code)"
        case .badKey:
            return "会员密钥无效（站点没给出会话 Cookie）"
        case .noKey:
            return "这个下载需要会员密钥"
        case .parse(let s):
            return "页面解析失败：\(s)"
        case .network(let s):
            return "网络错误：\(s)"
        }
    }
}

/// 与 Anna's Archive 的 HTTP 层。
/// 站点没有公开 API，全是服务端渲染 HTML，因此这里用「正则 + 文本窗口」容错解析。
final class AnnasClient {

    static let shared = AnnasClient()

    private let session: URLSession
    private(set) var mirror: Mirror = .gl

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 300
        cfg.waitsForConnectivity = true
        session = URLSession(configuration: cfg)
    }

    func setMirror(_ m: Mirror) {
        mirror = m
        CookieJar.shared.setMirror(m)
    }

    var base: String { mirror.base }

    // MARK: - 基础请求

    private func request(_ path: String, query: [URLQueryItem] = []) -> URLRequest? {
        guard var comps = URLComponents(string: base + path) else { return nil }
        if !query.isEmpty { comps.queryItems = query }
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url)
        CookieJar.shared.decorate(&req)
        return req
    }

    private func fetch(_ req: URLRequest, allowChallenge: Bool = false) async throws -> String {
        do {
            let (data, resp) = try await session.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let body = String(data: data, encoding: .utf8) ?? ""
            if HTML.looksLikeChallenge(body, status: status), !allowChallenge {
                throw AnnasError.challenge
            }
            if status >= 400 && status != 403 {
                throw AnnasError.http(status)
            }
            return body
        } catch let e as AnnasError {
            throw e
        } catch {
            throw AnnasError.network(error.localizedDescription)
        }
    }

    // MARK: - 连通性 / 人机校验

    /// 探测镜像是否可直接访问（false = 需要过盾）
    func probe() async -> (ok: Bool, status: Int) {
        guard let req = request("/") else { return (false, 0) }
        do {
            let (data, resp) = try await session.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let body = String(data: data, encoding: .utf8) ?? ""
            let challenged = HTML.looksLikeChallenge(body, status: status)
            return (status == 200 && !challenged, status)
        } catch {
            return (false, 0)
        }
    }

    // MARK: - 登录（会员密钥 → aa_ 会话 cookie）

    @discardableResult
    func login(key: String) async throws -> [String] {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AnnasError.noKey }
        guard let url = URL(string: base + "/account/") else { throw AnnasError.parse("bad account url") }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        CookieJar.shared.decorate(&req)
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = "key=\(trimmed.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? trimmed)".data(using: .utf8)

        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let body = String(data: data, encoding: .utf8) ?? ""
        if HTML.looksLikeChallenge(body, status: status) { throw AnnasError.challenge }

        // URLSession 会把 Set-Cookie 自动收进 HTTPCookieStorage
        let names = CookieJar.shared.sessionNames()
        if names.isEmpty { throw AnnasError.badKey }
        return names
    }

    // MARK: - 搜索

    func search(query: String, page: Int, filters: SearchFilters) async throws -> [BookResult] {
        var items: [URLQueryItem] = [.init(name: "q", value: query)]
        if page > 1 { items.append(.init(name: "page", value: String(page))) }
        items.append(contentsOf: filters.queryItems)
        guard let req = request("/search", query: items) else { throw AnnasError.parse("bad search url") }
        let html = try await fetch(req)
        let results = Self.parseSearch(html)
        if results.isEmpty && html.count < 2000 {
            throw AnnasError.parse("页面过短（\(html.count) 字节）")
        }
        return results
    }

    static func parseSearch(_ html: String) -> [BookResult] {
        let ns = html as NSString
        let anchors = HTML.matches("href=\"/md5/([a-f0-9]{32})\"", in: html)
        var out: [BookResult] = []
        var seen = Set<String>()

        for (i, m) in anchors.enumerated() {
            let md5Range = m.range(at: 1)
            guard md5Range.location != NSNotFound else { continue }
            let md5 = ns.substring(with: md5Range)
            if seen.contains(md5) { continue }

            // 只认标题锚点：紧邻上下文里要有 js-vim-focus
            let ctxFrom = max(0, m.range.location - 260)
            let ctxLen = m.range.location - ctxFrom
            let ctx = ctxLen > 0 ? ns.substring(with: NSRange(location: ctxFrom, length: ctxLen)) : ""
            guard ctx.lowercased().contains("js-vim-focus") else { continue }

            // 卡片窗口：到下一个 md5 锚点为止
            let winFrom = m.range.location
            let winTo: Int
            if i + 1 < anchors.count {
                winTo = anchors[i + 1].range.location
            } else {
                winTo = min(ns.length, winFrom + 12_000)
            }
            guard winTo > winFrom else { continue }
            let window = ns.substring(with: NSRange(location: winFrom, length: winTo - winFrom))

            var title = ""
            if let t = HTML.firstMatch("href=\"/md5/\(md5)\"[^>]*>(.*?)</a>", in: window), t.count > 1 {
                title = HTML.clean(HTML.stripTags(t[1]))
            }
            if title.isEmpty {
                title = HTML.firstMatch("href=\"/md5/\(md5)\"[^>]*>(.*?)</", in: window).map { HTML.clean(HTML.stripTags($0.count > 1 ? $0[1] : "")) } ?? ""
            }

            var author = Self.textAfterIcon("mdi--user-edit", in: window)
            var publisher = Self.textAfterIcon("mdi--company", in: window)

            var meta = ""
            if let mm = HTML.firstMatch("class=\"[^\"]*font-semibold[^\"]*text-sm[^\"]*\"[^>]*>(.*?)</div>", in: window) {
                meta = HTML.clean(HTML.stripTags(mm[1]))
            }
            if meta.isEmpty, let mm = HTML.firstMatch("leading-\\[1\\.2\\][^>]*>(.*?)</div>", in: window) {
                meta = HTML.clean(HTML.stripTags(mm[1]))
            }

            var cover: URL?
            if let c = HTML.firstMatch("src=\"([^\"]+)\"", in: window), c.count > 1 {
                var s = HTML.unescape(c[1])
                if s.hasPrefix("//") { s = "https:" + s }
                if s.hasPrefix("/") { s = AnnasClient.shared.base + s }
                cover = URL(string: s)
            }

            var language = "", format = "", size = "", year = ""
            for part in meta.components(separatedBy: "·") {
                let p = part.trimmingCharacters(in: .whitespaces)
                guard !p.isEmpty else { continue }
                let upper = p.uppercased()
                if p.range(of: "^[0-9.]+\\s?(MB|GB|KB|B)$", options: .regularExpression) != nil {
                    size = p
                } else if p.range(of: "^(19|20)\\d{2}$", options: .regularExpression) != nil {
                    year = p
                } else if p.count <= 6 && p.range(of: "^[A-Z0-9]{2,6}$", options: .regularExpression) != nil && upper == p {
                    format = p
                } else if language.isEmpty {
                    language = p
                }
            }

            if author.isEmpty && publisher.isEmpty {
                // 回退：从 meta 上一行取作者
                let lines = HTML.lines(window).filter { $0 != title && !$0.contains("·") }
                if let first = lines.first, first.count <= 60 { author = first }
            }

            seen.insert(md5)
            var r = BookResult(md5: md5, title: title.isEmpty ? md5 : title,
                               author: author, publisher: publisher,
                               format: format, size: size, year: year,
                               language: language, coverURL: cover, downloads: nil)
            if r.title.count > 300 { r.title = String(r.title.prefix(300)) }
            out.append(r)
        }
        return out
    }

    private static func textAfterIcon(_ icon: String, in window: String) -> String {
        guard let r = window.range(of: icon) else { return "" }
        let tail = String(window[r.upperBound...].prefix(500))
        if let m = HTML.firstMatch(">([^<>]{2,80})<", in: tail), m.count > 1 {
            return HTML.clean(HTML.unescape(m[1]))
        }
        return ""
    }

    // MARK: - 详情

    func detail(md5: String) async throws -> BookDetail {
        guard let req = request("/md5/\(md5)") else { throw AnnasError.parse("bad md5 url") }
        let html = try await fetch(req)

        let title = HTML.firstMatch("<h1[^>]*>(.*?)</h1>", in: html).map { HTML.clean(HTML.stripTags($0[1])) } ?? md5

        var description = ""
        if let d = HTML.firstMatch("class=\"[^\"]*js-md5-top-box-description[^\"]*\"[^>]*>(.*?)</div>", in: html) {
            description = HTML.clean(HTML.stripTags(d[1]))
        }
        if description.isEmpty, let d = HTML.firstMatch("name=\"description\" content=\"([^\"]+)\"", in: html) {
            description = HTML.clean(HTML.unescape(d[1]))
        }

        var cover: URL?
        if let c = HTML.firstMatch("src=\"([^\"]*(?:covers|/covers)[^\"]*)\"", in: html) ?? HTML.firstMatch("src=\"(https://[^\"]+\\.(?:jpg|jpeg|png|webp))\"", in: html), c.count > 1 {
            var s = HTML.unescape(c[1])
            if s.hasPrefix("//") { s = "https:" + s }
            cover = URL(string: s)
        }

        let slowPaths = HTML.all("href=\"(/slow_download/[^\"]+)\"", in: html)
        var slowLinks: [URL] = []
        for p in slowPaths {
            if let u = URL(string: base + HTML.unescape(p)) { slowLinks.append(u) }
        }

        var fast: URL?
        if let f = HTML.firstMatch("href=\"(/fast_download/[^\"]+)\"", in: html), f.count > 1 {
            fast = URL(string: base + HTML.unescape(f[1]))
        }

        let text = HTML.stripTags(html)
        func grab(_ label: String) -> String {
            if let m = HTML.firstMatch("\(label)\\s*[:：]\\s*([^\\n|]{1,80})", in: text), m.count > 1 {
                return HTML.clean(m[1])
            }
            return ""
        }

        var detail = BookDetail(md5: md5, title: title, author: "",
                                publisher: grab("Publisher"), year: grab("Year"),
                                language: grab("Language"), pages: grab("Pages"),
                                isbn: grab("ISBN"), description: description,
                                coverURL: cover, slowLinks: Array(slowLinks.prefix(6)),
                                fastLink: fast, rawTitle: title)

        // 作者：详情页的 <a> 常在 h1 下方
        if let a = HTML.firstMatch("<h1[^>]*>.*?</h1>\\s*(?:<[^>]+>\\s*){0,4}([^<]{2,80})", in: html) {
            let cand = HTML.clean(HTML.unescape(a[1]))
            if !cand.isEmpty && cand != title { detail.author = cand }
        }
        return detail
    }

    /// 下载次数（失败返回 nil，不影响主流程）
    func downloadsCount(md5: String) async -> Int? {
        guard let req = request("/dyn/md5/inline_info/\(md5)") else { return nil }
        guard let body = try? await fetch(req, allowChallenge: true) else { return nil }
        if let m = HTML.firstMatch("\"downloads_total\"\\s*:\\s*(\\d+)", in: body), m.count > 1 {
            return Int(m[1])
        }
        return nil
    }

    // MARK: - 快速下载（会员）

    func fastDownloadURL(md5: String, key: String) async throws -> URL {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw AnnasError.noKey }
        let items = [URLQueryItem(name: "md5", value: md5), URLQueryItem(name: "key", value: trimmed)]
        guard let req = request("/dyn/api/fast_download.json", query: items) else {
            throw AnnasError.parse("bad fast url")
        }
        let body = try await fetch(req, allowChallenge: true)
        guard let m = HTML.firstMatch("\"download_url\"\\s*:\\s*\"([^\"]+)\"", in: body), m.count > 1 else {
            if body.contains("error") {
                let msg = HTML.firstMatch("\"error\"\\s*:\\s*\"([^\"]+)\"", in: body).map { $0[1] } ?? "未知错误"
                throw AnnasError.parse(msg)
            }
            throw AnnasError.noKey
        }
        var s = HTML.unescape(m[1]).replacingOccurrences(of: "\\/", with: "/")
        if s.hasPrefix("//") { s = "https:" + s }
        guard let url = URL(string: s) else { throw AnnasError.parse("下载地址无效") }
        return url
    }
}
