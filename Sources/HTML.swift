import Foundation

/// 极简 HTML 工具：不做 DOM，只用正则 + 文本窗口。
/// 目标站的卡片结构会变，所以每个取值都允许多种模式并带回退。
enum HTML {

    static func matches(_ pattern: String, in text: String, options: NSRegularExpression.Options = [.caseInsensitive, .dotMatchesLineSeparators]) -> [NSTextCheckingResult] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: options) else { return [] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return re.matches(in: text, options: [], range: range)
    }

    static func firstMatch(_ pattern: String, in text: String) -> [String]? {
        guard let m = matches(pattern, in: text).first else { return nil }
        return groups(m, in: text)
    }

    static func groups(_ m: NSTextCheckingResult, in text: String) -> [String] {
        var out: [String] = []
        for i in 0..<m.numberOfRanges {
            if let r = Range(m.range(at: i), in: text) {
                out.append(String(text[r]))
            } else {
                out.append("")
            }
        }
        return out
    }

    static func all(_ pattern: String, in text: String, group: Int = 1) -> [String] {
        matches(pattern, in: text).compactMap { m in
            guard group < m.numberOfRanges, let r = Range(m.range(at: group), in: text) else { return nil }
            return String(text[r])
        }
    }

    static func stripTags(_ html: String) -> String {
        var s = html
        s = s.replacingOccurrences(of: "(?s)<script.*?</script>", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "(?s)<style.*?</style>", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "</(p|div|li|h[1-6])>", with: "\n", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        return unescape(s)
    }

    static func unescape(_ s: String) -> String {
        var out = s
        let table: [String: String] = [
            "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"",
            "&#39;": "'", "&apos;": "'", "&nbsp;": " ", "&#x27;": "'",
            "&mdash;": "—", "&ndash;": "–", "&hellip;": "…", "&middot;": "·"
        ]
        for (k, v) in table { out = out.replacingOccurrences(of: k, with: v) }
        // 数字实体
        if let re = try? NSRegularExpression(pattern: "&#(x?)([0-9a-fA-F]+);") {
            let ns = out as NSString
            var result = ""
            var last = 0
            for m in re.matches(in: out, options: [], range: NSRange(location: 0, length: ns.length)) {
                if m.range.location != NSNotFound {
                    result += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                    let hex = ns.substring(with: m.range(at: 1))
                    let num = ns.substring(with: m.range(at: 2))
                    if let value = UInt32(num, radix: hex.isEmpty ? 10 : 16), let scalar = Unicode.Scalar(value) {
                        result.append(Character(scalar))
                    }
                    last = m.range.location + m.range.length
                }
            }
            result += ns.substring(from: last)
            out = result
        }
        return out
    }

    /// 压缩空白
    static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 把 HTML 段落切成非空行
    static func lines(_ html: String) -> [String] {
        stripTags(html)
            .components(separatedBy: "\n")
            .map { clean($0) }
            .filter { !$0.isEmpty }
    }

    /// 判断是否是 DDoS-Guard / Cloudflare 的挑战页
    static func looksLikeChallenge(_ body: String, status: Int) -> Bool {
        if status == 403 || status == 429 || status == 503 { return true }
        let lower = body.lowercased()
        return lower.contains("ddos-guard") || lower.contains("just a moment")
            || lower.contains("challenge-platform") || lower.contains("checking your browser")
    }
}
