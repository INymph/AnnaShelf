import Foundation

/// 公开书源：古登堡（Gutendex）、Open Library、互联网档案馆、Z-Library。
/// 前三个走公开 JSON 接口，Z-Library 只能抓 HTML，且要用户自备个人域名与登录 cookie。
enum PublicSources {

    // MARK: - HTTP

    static let ua = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Mobile/15E148 Safari/604.1"

    static func data(_ url: URL, cookie: String? = nil, timeout: TimeInterval = 25) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        if let cookie, !cookie.isEmpty { req.setValue(cookie, forHTTPHeaderField: "Cookie") }
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw AnnasError.network("没有响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw AnnasError.http(http.statusCode)
        }
        return data
    }

    static func json(_ url: URL, cookie: String? = nil) async throws -> [String: Any] {
        let data = try await data(url, cookie: cookie)
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AnnasError.parse("返回的不是 JSON")
        }
        return obj
    }

    static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s
    }

    // MARK: - 古登堡（Gutendex）

    static func gutenberg(_ query: String, page: Int, language: String) async throws -> [BookResult] {
        var comps = URLComponents(string: "https://gutendex.com/books/")!
        var items = [URLQueryItem(name: "search", value: query),
                     URLQueryItem(name: "page", value: String(max(1, page)))]
        if !language.isEmpty { items.append(URLQueryItem(name: "languages", value: language)) }
        comps.queryItems = items
        guard let url = comps.url else { throw AnnasError.parse("拼不出地址") }

        let root = try await json(url)
        let results = (root["results"] as? [[String: Any]]) ?? []
        return results.compactMap { item -> BookResult? in
            guard let id = item["id"] as? Int else { return nil }
            let title = (item["title"] as? String) ?? "未命名"
            let authors = ((item["authors"] as? [[String: Any]]) ?? [])
                .compactMap { $0["name"] as? String }
                .joined(separator: "、")
            let langs = ((item["languages"] as? [String]) ?? []).joined(separator: "/")
            let formats = (item["formats"] as? [String: String]) ?? [:]

            let epub = formats["application/epub+zip"]
            let html = formats["text/html; charset=utf-8"] ?? formats["text/html"]
            let text = formats["text/plain; charset=utf-8"] ?? formats["text/plain"]
            let direct = (epub ?? html ?? text).flatMap { URL(string: $0) }
            let format = epub != nil ? "EPUB" : (html != nil ? "HTML" : (text != nil ? "TXT" : ""))

            return BookResult(
                md5: "gutenberg-\(id)",
                title: title,
                author: authors,
                publisher: "Project Gutenberg",
                format: format,
                size: "",
                year: "",
                language: langs,
                coverURL: formats["image/jpeg"].flatMap { URL(string: $0) },
                downloads: (item["download_count"] as? Int),
                source: .gutenberg,
                direct: direct,
                page: URL(string: "https://www.gutenberg.org/ebooks/\(id)")
            )
        }
    }

    // MARK: - Open Library

    static func openLibrary(_ query: String, page: Int, language: String) async throws -> [BookResult] {
        var comps = URLComponents(string: "https://openlibrary.org/search.json")!
        var items = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "page", value: String(max(1, page))),
            URLQueryItem(name: "limit", value: "25"),
            URLQueryItem(name: "fields",
                         value: "key,title,author_name,first_publish_year,language,cover_i,ia,ebook_access,edition_count,publisher"),
        ]
        if !language.isEmpty { items.append(URLQueryItem(name: "language", value: language)) }
        comps.queryItems = items
        guard let url = comps.url else { throw AnnasError.parse("拼不出地址") }

        let root = try await json(url)
        let docs = (root["docs"] as? [[String: Any]]) ?? []
        return docs.compactMap { doc -> BookResult? in
            guard let key = doc["key"] as? String else { return nil }
            let title = (doc["title"] as? String) ?? "未命名"
            let authors = ((doc["author_name"] as? [String]) ?? []).joined(separator: "、")
            let langs = ((doc["language"] as? [String]) ?? []).prefix(2).joined(separator: "/")
            let year = (doc["first_publish_year"] as? Int).map(String.init) ?? ""
            let cover = (doc["cover_i"] as? Int).flatMap {
                URL(string: "https://covers.openlibrary.org/b/id/\($0)-M.jpg")
            }
            let access = (doc["ebook_access"] as? String) ?? ""
            let publishers = ((doc["publisher"] as? [String]) ?? []).first ?? "Open Library"
            let format: String
            switch access {
            case "public": format = "可下载"
            case "borrowable": format = "可借阅"
            case "printdisabled": format = "受限"
            default: format = access.isEmpty ? "" : "不可借"
            }
            let ia = ((doc["ia"] as? [String]) ?? []).first
            let direct = ia.flatMap { URL(string: "https://archive.org/download/\($0)/\($0).pdf") }
            return BookResult(
                md5: key.hasPrefix("/") ? String(key.dropFirst()) : key,
                title: title,
                author: authors,
                publisher: publishers,
                format: format,
                size: "",
                year: year,
                language: langs,
                coverURL: cover,
                downloads: nil,
                source: .openlibrary,
                direct: access == "public" ? direct : nil,
                page: URL(string: "https://openlibrary.org\(key)")
            )
        }
    }

    // MARK: - 互联网档案馆

    static func archive(_ query: String, page: Int, language: String) async throws -> [BookResult] {
        var q = "\(query) AND mediatype:texts"
        if !language.isEmpty { q += " AND language:(\(language))" }
        var comps = URLComponents(string: "https://archive.org/advancedsearch.php")!
        comps.queryItems = [
            URLQueryItem(name: "q", value: q),
            URLQueryItem(name: "fl[]", value: "identifier"),
            URLQueryItem(name: "fl[]", value: "title"),
            URLQueryItem(name: "fl[]", value: "creator"),
            URLQueryItem(name: "fl[]", value: "year"),
            URLQueryItem(name: "fl[]", value: "language"),
            URLQueryItem(name: "fl[]", value: "downloads"),
            URLQueryItem(name: "rows", value: "30"),
            URLQueryItem(name: "page", value: String(max(1, page))),
            URLQueryItem(name: "output", value: "json"),
        ]
        guard let url = comps.url else { throw AnnasError.parse("拼不出地址") }

        let root = try await json(url)
        let docs = (((root["response"] as? [String: Any])?["docs"]) as? [[String: Any]]) ?? []
        return docs.compactMap { doc -> BookResult? in
            guard let id = doc["identifier"] as? String else { return nil }
            let title = (doc["title"] as? String) ?? ((doc["title"] as? [String])?.first ?? "未命名")
            let creator: String
            if let s = doc["creator"] as? String {
                creator = s
            } else if let arr = doc["creator"] as? [String] {
                creator = arr.prefix(2).joined(separator: "、")
            } else {
                creator = ""
            }
            let year = (doc["year"] as? String) ?? (doc["year"] as? Int).map(String.init) ?? ""
            let lang = (doc["language"] as? String) ?? ((doc["language"] as? [String])?.first ?? "")
            return BookResult(
                md5: id,
                title: title,
                author: creator,
                publisher: "Internet Archive",
                format: "",
                size: "",
                year: year,
                language: lang,
                coverURL: URL(string: "https://archive.org/services/img/\(id)"),
                downloads: (doc["downloads"] as? Int),
                source: .archive,
                direct: nil,
                page: URL(string: "https://archive.org/details/\(id)")
            )
        }
    }

    /// 档案馆的下载地址要再问一次 metadata，挑一个能直接下的文件
    static func archiveFiles(_ identifier: String) async throws -> [URL] {
        let root = try await json(URL(string: "https://archive.org/metadata/\(identifier)")!)
        let files = (root["files"] as? [[String: Any]]) ?? []
        let ranked = files.compactMap { f -> (Int, String)? in
            guard let name = f["name"] as? String else { return nil }
            let fmt = ((f["format"] as? String) ?? "").lowercased()
            let lower = name.lowercased()
            var score = 99
            if lower.hasSuffix(".epub") || fmt.contains("epub") { score = 0 }
            else if lower.hasSuffix(".pdf") || fmt.contains("pdf") { score = 2 }
            else if lower.hasSuffix(".txt") || fmt.contains("djvu") { score = 4 }
            else if lower.hasSuffix(".mobi") || lower.hasSuffix(".azw3") { score = 3 }
            return score < 99 ? (score, name) : nil
        }
        .sorted { $0.0 < $1.0 }
        .prefix(3)
        .compactMap { URL(string: "https://archive.org/download/\(identifier)/\(enc($0.1))") }
        return Array(ranked)
    }

    // MARK: - Z-Library

    /// 返回 (结果, 是否被挡)
    static func zlibrary(_ query: String, page: Int, config: ZLConfig)
        async throws -> (results: [BookResult], blocked: Bool) {

        let domain = config.normalizedDomain
        guard !domain.isEmpty else { throw AnnasError.noKey }
        guard let url = URL(string: "https://\(domain)/s/\(enc(query))?page=\(max(1, page))") else {
            throw AnnasError.parse("个人域名不对")
        }
        let data = try await data(url, cookie: config.cookie)
        let html = String(data: data, encoding: .utf8) ?? ""

        let plain = html.lowercased()
        if plain.contains("cf-browser-verification") || plain.contains("just a moment")
            || plain.contains("captcha") && html.count < 8000 {
            return ([], true)
        }

        var hits: [BookResult] = []

        // 新版前端是自定义元素 <z-bookcard ...>
        for attrs in HTML.all(#"<z-bookcard([^>]*)>"#, in: html) {
            let a = attributes(attrs)
            guard let href = a["href"] ?? a["data-href"] else { continue }
            let title = a["title"] ?? a["data-title"] ?? ""
            guard !title.isEmpty else { continue }
            hits.append(makeZL(attrs: a, href: href, title: title, domain: domain))
        }

        // 旧版兜底：/book/ 链接 + 邻近文本
        if hits.isEmpty {
            for m in HTML.matches(#"href="([^"]*/book/[^"]+)"[^>]*>([^<]{2,120})"#, in: html) {
                let g = HTML.groups(m, in: html)
                guard g.count >= 3, !g[1].isEmpty else { continue }
                let href = g[1]
                let title = HTML.clean(HTML.stripTags(g[2]))
                guard !title.isEmpty else { continue }
                hits.append(
                    BookResult(
                        md5: href,
                        title: title,
                        author: "",
                        publisher: "Z-Library",
                        format: "",
                        size: "",
                        year: "",
                        language: "",
                        coverURL: nil,
                        downloads: nil,
                        source: .zlibrary,
                        direct: nil,
                        page: URL(string: href.hasPrefix("http") ? href : "https://\(domain)\(href)")
                    )
                )
            }
        }

        return (hits, false)
    }

    private static func makeZL(attrs a: [String: String], href: String, title: String, domain: String) -> BookResult {
        let pageURL = URL(string: href.hasPrefix("http") ? href : "https://\(domain)\(href)")
        let cover = a["cover"] ?? a["data-cover"] ?? a["image"]
        return BookResult(
            md5: a["id"] ?? href,
            title: title,
            author: a["author"] ?? "",
            publisher: a["publisher"] ?? "Z-Library",
            format: (a["extension"] ?? "").uppercased(),
            size: a["filesize"] ?? "",
            year: a["year"] ?? "",
            language: a["language"] ?? "",
            coverURL: cover.flatMap { URL(string: $0.hasPrefix("http") ? $0 : "https://\(domain)\($0)") },
            downloads: nil,
            source: .zlibrary,
            direct: nil,
            page: pageURL
        )
    }

    static func attributes(_ raw: String) -> [String: String] {
        var out: [String: String] = [:]
        for m in HTML.matches(#"([a-zA-Z_:][\w:\-]*)\s*=\s*"([^"]*)""#, in: raw) {
            let g = HTML.groups(m, in: raw)
            if g.count >= 3, !g[1].isEmpty { out[g[1].lowercased()] = g[2] }
        }
        for m in HTML.matches(#"([a-zA-Z_:][\w:\-]*)\s*=\s*'([^']*)'"#, in: raw) {
            let g = HTML.groups(m, in: raw)
            if g.count >= 3, !g[1].isEmpty, out[g[1].lowercased()] == nil {
                out[g[1].lowercased()] = g[2]
            }
        }
        return out
    }
}

// MARK: - Z-Library 配置

struct ZLConfig {
    /// 形如 `https://abc123.z-lib.gs` 或 `abc123.z-lib.gs`
    var domain: String = ""
    /// 形如 `remix_userid=...; remix_userkey=...`
    var cookie: String = ""

    var normalizedDomain: String {
        var d = domain.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://", "http://"] where d.lowercased().hasPrefix(prefix) {
            d = String(d.dropFirst(prefix.count))
        }
        while d.hasSuffix("/") { d.removeLast() }
        return d
    }
}
