import Foundation

// 裁判所ウェブサイト「裁判例検索」をひく（人が検索するのと同じ形で、押したときに1回ずつ）

enum CourtKind: String, CaseIterable, Identifiable {
    case all = "すべて", supreme = "最高裁", high = "高裁", lower = "下級裁", admin = "行政", labor = "労働", ip = "知財"
    var id: String { rawValue }
    var code: String? {
        switch self {
        case .all: nil
        case .supreme: "1"
        case .high: "2"
        case .lower: "3"
        case .admin: "4"
        case .labor: "5"
        case .ip: "6 7"
        }
    }
}

struct CaseRow: Codable, Hashable, Identifiable {
    var id: String              // 89422
    var page: String            // detail2
    var collection: String      // 最高裁判例
    var number: String          // 令和1(許)11
    var name: String
    var date: String
    var court: String
    var result: String          // 判決・棄却
    /// 令和2年3月24日 → 20200324
    var day: Int {
        guard let g = Courts.groups("(明治|大正|昭和|平成|令和)(元|\\d+)年(\\d+)月(\\d+)日", Numerals.half(date)).first,
              let base = ["明治": 1867, "大正": 1911, "昭和": 1925, "平成": 1988, "令和": 2018][g[1]] else { return 9999_12_31 }
        return (base + (g[2] == "元" ? 1 : Int(g[2]) ?? 1)) * 10000 + (Int(g[3]) ?? 1) * 100 + (Int(g[4]) ?? 1)
    }
    var url: URL { URL(string: "https://www.courts.go.jp/hanrei/\(id)/\(page)/index.html")! }
}

struct CaseList {
    var total = 0
    var rows: [CaseRow] = []
}

struct CaseDetail {
    struct Field: Hashable { let name: String, value: String }
    var fields: [Field] = []
    var pdf: URL?
    subscript(_ n: String) -> String { fields.first { $0.name == n }?.value ?? "" }
}

enum CourtError: LocalizedError {
    case tooMany(Int), changed
    var errorDescription: String? {
        switch self {
        case .tooMany(let n): "\(n)件みつかりました。裁判所の検索は2000件をこえると結果を出さないので、ことばを足してしぼってください。"
        case .changed: "裁判所のページの形が変わったようで、読みとれませんでした。"
        }
    }
}

enum Courts {
    static let pageSize = 30

    static func searchURL(any: String, also: String, kind: CourtKind, offset: Int = 0) -> URL {
        var c = URLComponents(string: "https://www.courts.go.jp/hanrei/search1/index.html")!
        var q = [URLQueryItem(name: "query1", value: any)]
        if !also.isEmpty { q.append(.init(name: "query2", value: also)) }
        if let k = kind.code { q.append(.init(name: "courtCaseType", value: k)) }
        if offset > 0 { q.append(.init(name: "offset", value: String(offset))) }
        c.queryItems = q
        return c.url!
    }

    static func search(any: String, also: String, kind: CourtKind, offset: Int = 0) async throws -> CaseList {
        try list(String(decoding: try await EGov.get(searchURL(any: any, also: also, kind: kind, offset: offset), timeout: 60), as: UTF8.self))
    }

    static func detail(_ c: CaseRow) async throws -> CaseDetail {
        try detail(String(decoding: try await EGov.get(c.url), as: UTF8.self))
    }

    // MARK: 読みとり

    static func groups(_ pattern: String, _ s: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
        }
    }

    /// タグを外して、空でない行だけにする
    static func lines(_ s: String) -> [String] {
        var t = s.replacingOccurrences(of: "(?s)<!--.*?-->", with: "", options: .regularExpression)
            .replacingOccurrences(of: "<br[^>]*>", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (a, b) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#039;", "'"), ("&#39;", "'"), ("&nbsp;", " "), ("&emsp;", "　"), ("&amp;", "&")] {
            t = t.replacingOccurrences(of: a, with: b)
        }
        return t.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static func list(_ h: String) throws -> CaseList {
        if h.contains("検索結果が2000件を超えました") {
            throw CourtError.tooMany(groups("件数取得用全文検索：(\\d+)件", h).first.flatMap { Int($0[1]) } ?? 2001)
        }
        var out = CaseList()
        out.total = groups("([\\d,]+)件中", h).first.flatMap { Int($0[1].replacingOccurrences(of: ",", with: "")) } ?? 0
        guard let start = h.range(of: "search-result-table") else {
            if out.total == 0, h.contains("hanrei-search") { return out }
            throw CourtError.changed
        }
        for tr in groups("<tr>(.*?)</tr>", String(h[start.lowerBound...])) {
            guard let link = groups("href=\"[^\"]*?/(\\d+)/(detail\\d)/index.html\"[^>]*>(.*?)</a>", tr[1]).first else { continue }
            let ps = groups("<p>(.*?)</p>", tr[1]).map { lines($0[1]) }
            let head = ps.first ?? [], info = ps.count > 1 ? ps[1] : []
            // 事件番号のない判例もあるので、番号の形を見てから分ける
            let numbered = head.first?.range(of: "^(明治|大正|昭和|平成|令和).*\\d", options: .regularExpression) != nil
            // 支部は裁判所の名前につなげる
            let branch = info.count > 2 && info[2].hasSuffix("支部")
            out.rows.append(CaseRow(
                id: link[1], page: link[2], collection: lines(link[3]).joined(),
                number: numbered ? head[0] : "", name: head.dropFirst(numbered ? 1 : 0).joined(separator: " "),
                date: info.first ?? "", court: info.count > 1 ? info[1] + (branch ? info[2] : "") : "",
                result: info.dropFirst(branch ? 3 : 2).prefix { !$0.contains("裁判所") && $0.count < 12 }.joined(separator: "・")))
        }
        if out.total > 0 && out.rows.isEmpty { throw CourtError.changed }
        return out
    }

    static func detail(_ h: String) throws -> CaseDetail {
        var d = CaseDetail()
        for g in groups("<dt>(.*?)</dt>\\s*<dd>(.*?)</dd>", h) {
            let n = lines(g[1]).joined(), v = lines(g[2]).joined(separator: "\n")
            if !n.isEmpty, !v.isEmpty, !n.hasPrefix("全文"), !n.hasPrefix("添付") { d.fields.append(.init(name: n, value: v)) }
        }
        if let f = groups("assets/hanrei/+(hanrei-pdf-\\d+\\.pdf)", h).first {
            d.pdf = URL(string: "https://www.courts.go.jp/assets/hanrei/\(f[1])")
        }
        guard !d["裁判年月日"].isEmpty else { throw CourtError.changed }
        return d
    }
}

// MARK: - 参照法条（民訴法２２０条３号，刑訴法322條）を、条文への道しるべに

struct LawRef: Hashable, Identifiable {
    var law: String
    var num: String         // 220、724_2
    var label: String
    var id: String { label }

    /// date = 判例の日（20200324）。全面改正より前の判例の条は「旧民訴法」のように、いまの法律と分ける
    static func parse(_ s: String, on date: Int = 9999_12_31) -> [LawRef] {
        var out: [LawRef] = [], last = ""
        let plain = Numerals.half(s).replacingOccurrences(of: "條", with: "条").replacingOccurrences(of: "舊", with: "旧")
            // 「民訴法（平成8年法律第109号による改正前のもの）」も旧法
            .replacingOccurrences(of: "(民訴法|民事訴訟法)[（(][^）)]*平成8年法律第?109号[^）)]*[）)]", with: "旧民訴法", options: .regularExpression)
            .replacingOccurrences(of: "[（(][^）)]*[）)]", with: "", options: .regularExpression)
            // 「２５４条ノ３」の「ノ」だけを直す（児童ポルノの「ノ」はそのまま）
            .replacingOccurrences(of: "(?<=[条0-9一二三四五六七八九十])ノ(?=[0-9一二三四五六七八九十])", with: "の", options: .regularExpression)
        let n = "[0-9一二三四五六七八九十百千〇]+"
        for g in Courts.groups("([^\\s,，、､。・;；0-9]*?)第?(\(n))条((?:の\(n))*)((?:第?\(n)[項号])*)", plain) {
            let name = g[1]
            // 「同法」「同」は、ひとつ前の法令
            if !name.isEmpty, !name.hasPrefix("同") { last = Shelf.isFormer(name, on: date) ? "旧" + name : name }
            guard last.range(of: "(法|令|規則|罰則|条例|律)$", options: .regularExpression) != nil,
                  let num = Numerals.articleNum(g[2] + "条" + g[3]) else { continue }
            let r = LawRef(law: last, num: num, label: "\(last)\(g[2])条\(g[3])\(g[4])")
            if !out.contains(r) { out.append(r) }
        }
        return out
    }
}
