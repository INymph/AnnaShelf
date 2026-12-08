import Foundation

// MARK: - 镜像

enum Mirror: String, CaseIterable, Identifiable {
    case gl = "annas-archive.gl"
    case gd = "annas-archive.gd"
    case pk = "annas-archive.pk"

    var id: String { rawValue }
    var base: String { "https://" + rawValue }
    var label: String { "." + String(rawValue.split(separator: ".").last ?? "gl") }
}

// MARK: - 书源

enum BookSource: String, CaseIterable, Identifiable {
    case annas
    case gutenberg
    case openlibrary
    case archive
    case zlibrary

    var id: String { rawValue }

    var name: String {
        switch self {
        case .annas: return "安娜"
        case .gutenberg: return "古登堡"
        case .openlibrary: return "Open Library"
        case .archive: return "档案馆"
        case .zlibrary: return "Z-Library"
        }
    }

    var short: String {
        switch self {
        case .annas: return "安娜"
        case .gutenberg: return "古登堡"
        case .openlibrary: return "OL"
        case .archive: return "IA"
        case .zlibrary: return "Z-Lib"
        }
    }

    /// 需要用户自备凭据（会员密钥 / 个人域名 + cookie）
    var needsCredential: Bool { self == .annas || self == .zlibrary }

    var hint: String {
        switch self {
        case .annas: return "全站检索，会员密钥可走直链"
        case .gutenberg: return "公共领域，EPUB 直下"
        case .openlibrary: return "目录全，多数需借阅"
        case .archive: return "扫描件与电子书，直链下载"
        case .zlibrary: return "需个人域名与登录 cookie"
        }
    }
}

// MARK: - 搜索结果

struct BookResult: Identifiable, Hashable {
    let md5: String
    var title: String
    var author: String
    var publisher: String
    var format: String
    var size: String
    var year: String
    var language: String
    var coverURL: URL?
    var downloads: Int?
    var source: BookSource = .annas
    /// 可直接下载的文件地址（古登堡 / 档案馆等）
    var direct: URL?
    /// 详情页或下载页
    var page: URL?

    var id: String { "\(source.rawValue):\(md5)" }

    var subtitle: String {
        let parts = [author, publisher].filter { !$0.isEmpty }
        return parts.joined(separator: " · ")
    }

    var metaLine: String {
        [language, format, size, year].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

// MARK: - 详情

struct BookDetail {
    var md5: String
    var title: String
    var author: String
    var publisher: String
    var year: String
    var language: String
    var pages: String
    var isbn: String
    var description: String
    var coverURL: URL?
    var slowLinks: [URL]
    var fastLink: URL?
    var rawTitle: String
}

// MARK: - 下载任务

enum DownloadState: Equatable {
    case waiting
    case running(Double)
    case finished(URL)
    case failed(String)
}

struct DownloadJob: Identifiable {
    let id = UUID()
    var md5: String
    var title: String
    var fileName: String
    var state: DownloadState = .waiting
    var totalBytes: Int64 = 0
    var writtenBytes: Int64 = 0
}

// MARK: - 筛选

struct SearchFilters {
    var ext: String = ""
    var language: String = ""
    var sort: String = ""

    var isEmpty: Bool { ext.isEmpty && language.isEmpty && sort.isEmpty }

    var queryItems: [URLQueryItem] {
        var items: [URLQueryItem] = []
        if !ext.isEmpty { items.append(.init(name: "ext", value: ext)) }
        if !language.isEmpty { items.append(.init(name: "lang", value: language)) }
        if !sort.isEmpty { items.append(.init(name: "sort", value: sort)) }
        return items
    }
}

enum FilterOptions {
    static let formats: [(String, String)] = [
        ("", "全部格式"), ("epub", "EPUB"), ("pdf", "PDF"), ("mobi", "MOBI"),
        ("azw3", "AZW3"), ("djvu", "DJVU"), ("cbz", "CBZ"), ("fb2", "FB2"), ("txt", "TXT")
    ]

    static let languages: [(String, String)] = [
        ("", "全部语言"), ("zh", "中文"), ("en", "英语"), ("ja", "日语"),
        ("fr", "法语"), ("de", "德语"), ("ru", "俄语"), ("es", "西班牙语")
    ]

    static let sorts: [(String, String)] = [
        ("", "相关度"), ("newest", "最新"), ("oldest", "最早"),
        ("largest", "最大"), ("smallest", "最小")
    ]
}
