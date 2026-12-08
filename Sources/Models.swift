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

    var id: String { md5 }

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
