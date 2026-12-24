import Foundation

// MARK: - 条文の形（画面なしで試せるように、SwiftUI は使わない）

struct LawInfo: Codable, Hashable, Identifiable {
    var id: String          // e-Gov の法令ID
    var title: String
    var number: String      // 明治二十九年法律第八十九号
    var abbrev: String = ""
}

/// 条文の1行。項・号・イロハを、字下げの深さで表す
struct LawLine: Hashable {
    var indent = 0
    var label = ""
    var text = ""
    /// 表の1行のときだけ入る
    var cells: [String]? = nil
}

struct LawBlock: Identifiable, Hashable {
    enum Kind: Hashable { case heading(Int), article, loose }
    let id: Int
    var kind: Kind
    var title = ""          // 見出し、または「第七百九条」
    var caption = ""        // （不法行為による損害賠償）
    var num = ""            // 709、724_2
    var lines: [LawLine] = []
    var suppl = false       // 附則の中か

    func contains(_ q: String) -> Bool {
        title.contains(q) || caption.contains(q)
            || lines.contains { $0.text.contains(q) || $0.cells?.contains { $0.contains(q) } == true }
    }
}

struct LawText {
    var info: LawInfo
    var revisionDate = ""       // 2026-06-24
    var amendedBy = ""
    var blocks: [LawBlock] = []

    /// 709 や 724_2 の条（本則だけをさがす）
    func article(_ num: String) -> LawBlock? {
        blocks.first { $0.kind == .article && !$0.suppl && $0.num == num }
            ?? blocks.first { b in
                // 「第百条から第百二条まで　削除」は Num が 100:102 になっている
                guard b.kind == .article, !b.suppl, b.num.contains(":"), let n = Int(num) else { return false }
                let r = b.num.split(separator: ":").compactMap { Int($0) }
                return r.count == 2 && r[0] <= n && n <= r[1]
            }
    }
}

// MARK: - 数字

enum Numerals {
    static func half(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.map {
            (0xFF10...0xFF19).contains($0.value) ? UnicodeScalar($0.value - 0xFEE0)! : $0
        }))
    }
    static func full(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.map {
            (0x30...0x39).contains($0.value) ? UnicodeScalar($0.value + 0xFEE0)! : $0
        }))
    }

    /// 七百九 → 709、七〇九 → 709
    static func kanji(_ s: String) -> Int? {
        let digits: [Character: Int] = ["〇": 0, "零": 0, "一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        let units: [Character: Int] = ["十": 10, "百": 100, "千": 1000]
        guard !s.isEmpty else { return nil }
        if !s.contains(where: { units[$0] != nil }) {
            var n = 0
            for c in s { guard let d = digits[c], n < 100_000 else { return nil }; n = n * 10 + d }
            return n
        }
        var total = 0, cur = 0
        for c in s {
            if let d = digits[c] { cur = d }
            else if let u = units[c] { total += max(cur, 1) * u; cur = 0 }
            else { return nil }
        }
        return total + cur
    }

    /// 「709」「第７２４条の２」「七百九条」 → 709、724_2。条の番号に見えなければ nil
    static func articleNum(_ raw: String) -> String? {
        var s = half(raw).trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("第") { s.removeFirst() }
        s = s.replacingOccurrences(of: "条", with: "").replacingOccurrences(of: "條", with: "")
        for c in ["ノ", "-", "_"] { s = s.replacingOccurrences(of: c, with: "の") }
        let parts = s.components(separatedBy: "の").map { Int($0) ?? kanji($0) }
        guard parts.allSatisfy({ $0 != nil }) else { return nil }
        return parts.map { String($0!) }.joined(separator: "_")
    }

    /// 724_2 → ７２４条の２（判例集での書き方）
    static func courtStyle(_ num: String) -> String {
        let p = num.split(separator: "_").map { full(String($0)) }
        guard let f = p.first else { return "" }
        return f + "条" + p.dropFirst().map { "の" + $0 }.joined()
    }
}

// MARK: - e-Gov の XML を読む

final class LawParser: NSObject, XMLParserDelegate {
    private var law = LawText(info: LawInfo(id: "", title: "", number: ""))
    private var stack: [String] = []
    private var buffer = ""
    private var collecting: String?      // いま文字を集めている要素
    private var skip = 0                 // 目次とふりがなは読まない
    private var suppl = false
    private var supplLaw = ""
    private var article: LawBlock?
    private var label = ""
    private var cells: [String]?
    private var inColumn = false

    static func parse(_ data: Data) throws -> LawText {
        let me = LawParser(), xml = XMLParser(data: data)
        xml.delegate = me
        guard xml.parse(), !me.law.blocks.isEmpty else { throw LawError.unreadable }
        return me.law
    }

    private static let meta: Set<String> = ["law_id", "law_num", "law_title", "abbrev", "amendment_enforcement_date", "amendment_law_title"]
    private static let plain: Set<String> = ["Sentence", "EnactStatement", "ArticleCaption", "ParagraphCaption", "ParagraphNum", "RelatedArticleNum", "SupplNote", "ArithFormula"]
    private static let headings: [String: Int] = ["PartTitle": 0, "ChapterTitle": 1, "SectionTitle": 2, "SubsectionTitle": 3, "DivisionTitle": 4]

    private func isContainer(_ e: String) -> Bool {
        if e == "LawTitle" { return false }
        return Self.meta.contains(e) || Self.plain.contains(e)
            || e.hasSuffix("Sentence") || e.hasSuffix("Title") || e.hasSuffix("Label")
    }

    private func indent() -> Int {
        stack.filter { e in
            if e == "Item" || e == "List" { return true }
            return (e.hasPrefix("Subitem") || e.hasPrefix("Sublist")) && !e.hasSuffix("Sentence") && !e.hasSuffix("Title")
        }.count
    }

    private func add(_ kind: LawBlock.Kind, title: String = "", lines: [LawLine] = []) {
        law.blocks.append(LawBlock(id: law.blocks.count, kind: kind, title: title, lines: lines, suppl: suppl))
    }

    private func add(line: LawLine) {
        if article != nil { article!.lines.append(line) } else { add(.loose, lines: [line]) }
    }

    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
        stack.append(e)
        if skip > 0 || e == "TOC" || e == "Rt" { skip += 1; return }
        switch e {
        case "SupplProvision": suppl = true; supplLaw = a["AmendLawNum"] ?? ""
        case "Article": article = LawBlock(id: -1, kind: .article, num: a["Num"] ?? "", suppl: suppl)
        case "TableRow", "TableHeaderRow": cells = []
        case "TableColumn", "TableHeaderColumn": inColumn = true; buffer = ""
        case "Column": if collecting != nil, buffer.contains(where: { !$0.isWhitespace }) { buffer += "　" }
        case "Fig":
            if inColumn || collecting != nil { buffer += "（図）" }
            else { add(line: LawLine(indent: indent(), text: "（ここに図があります。原文で見てください）")) }
        default: break
        }
        if collecting == nil, !inColumn, isContainer(e) { collecting = e; buffer = "" }
    }

    func parser(_ p: XMLParser, foundCharacters s: String) {
        if skip == 0, collecting != nil || inColumn { buffer += s }
    }

    private func take() -> String {
        defer { buffer = "" }
        guard buffer.contains("\n") else { return buffer }
        return buffer.replacingOccurrences(of: "[ \\t]*\\n[ \\t]*", with: "", options: .regularExpression)
    }

    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        defer { stack.removeLast() }
        if skip > 0 { skip -= 1; return }
        if inColumn {
            if e == "TableColumn" || e == "TableHeaderColumn" { cells?.append(take()); inColumn = false }
            else if e.hasSuffix("Title") || e.hasSuffix("Num") { buffer += "　" }
            return
        }
        switch e {
        case "TableRow", "TableHeaderRow":
            if let c = cells, !c.allSatisfy(\.isEmpty) { add(line: LawLine(cells: c)) }
            cells = nil
        case "Article":
            if let a = article {
                article = nil
                law.blocks.append(LawBlock(id: law.blocks.count, kind: .article, title: a.title, caption: a.caption,
                                           num: a.num, lines: a.lines, suppl: a.suppl))
            }
        case "SupplProvision": suppl = false
        default: break
        }
        guard collecting == e else { return }
        collecting = nil
        let t = take()
        switch e {
        case "law_id": if law.info.id.isEmpty { law.info.id = t }
        case "law_num": if law.info.number.isEmpty { law.info.number = t }
        case "law_title": if law.info.title.isEmpty { law.info.title = t }
        case "abbrev": law.info.abbrev = t
        case "amendment_enforcement_date": law.revisionDate = t
        case "amendment_law_title": law.amendedBy = t
        case "ArticleCaption": article?.caption = t
        case "ArticleTitle": article?.title = t
        case "SupplProvisionLabel": add(.heading(0), title: supplLaw.isEmpty ? "附則" : "附則（\(supplLaw)）")
        case "ParagraphNum", "ItemTitle": label = t
        case "ParagraphCaption", "TableStructTitle", "RelatedArticleNum":
            if !t.isEmpty { add(line: LawLine(indent: indent(), text: t)) }
        default:
            if let level = Self.headings[e] { add(.heading(level), title: t); return }
            if e.hasSuffix("Title") {
                if e.hasPrefix("Sub") { label = t }
                else if !t.isEmpty { add(.heading(e.contains("Appdx") ? 0 : 1), title: t) }
                return
            }
            if t.isEmpty && label.isEmpty { return }
            add(line: LawLine(indent: indent(), label: label, text: t))
            label = ""
        }
    }
}

enum LawError: LocalizedError {
    case unreadable, offline, status(Int), notFound(String)
    var errorDescription: String? {
        switch self {
        case .unreadable: "届いたデータを読みとれませんでした。"
        case .offline: "ネットにつながりませんでした。"
        case .status(let c): "相手のサーバーが応えませんでした（\(c)）。少し待って、もう一度ためしてください。"
        case .notFound(let s): "「\(s)」は、いまの法令の中に見つかりませんでした。"
        }
    }
}

// MARK: - e-Gov 法令API（Version 2）

struct SentenceHit: Identifiable, Hashable {
    let law: LawInfo
    let snippets: [String]
    var id: String { law.id }
}

enum EGov {
    private static let base = "https://laws.e-gov.go.jp/api/2/"

    static func get(_ url: URL, timeout: TimeInterval = 40) async throws -> Data {
        do {
            let (d, res) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: timeout))
            let code = (res as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else { throw LawError.status(code) }
            return d
        } catch let e as URLError {
            if e.code == .cancelled { throw CancellationError() }
            throw LawError.offline
        }
    }

    private static func url(_ path: String, _ q: [String: String]) -> URL {
        var c = URLComponents(string: base + path)!
        c.queryItems = q.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.url!
    }

    private struct Info: Decodable { let law_id: String; let law_num: String }
    private struct Rev: Decodable { let law_title: String; let abbrev: String?; let repeal_status: String? }
    private struct Sent: Decodable { let text: String }
    private struct Row: Decodable { let law_info: Info; let revision_info: Rev; let sentences: [Sent]? }
    private struct Laws: Decodable { let laws: [Row] }
    private struct Items: Decodable { let total_count: Int; let items: [Row] }

    private static func info(_ r: Row) -> LawInfo {
        LawInfo(id: r.law_info.law_id, title: r.revision_info.law_title, number: r.law_info.law_num, abbrev: r.revision_info.abbrev ?? "")
    }

    /// 法令名（略称でも）でさがす。ぴったりの名前、短い名前を先に
    static func search(title q: String) async throws -> [LawInfo] {
        let d = try await get(url("laws", ["law_title": q, "limit": "100"]))
        func rank(_ l: LawInfo) -> Int {
            if l.title == q || l.abbrev.components(separatedBy: ",").contains(q) { return 0 }
            return l.title.hasPrefix(q) ? 1 : 2
        }
        return try JSONDecoder().decode(Laws.self, from: d).laws
            .filter { ($0.revision_info.repeal_status ?? "None") == "None" }.map(info)
            .sorted { (rank($0), $0.title.count) < (rank($1), $1.title.count) }
    }

    /// 条文に出てくることばでさがす
    static func search(words: String) async throws -> (total: Int, hits: [SentenceHit]) {
        let d = try await get(url("keyword", ["keyword": words, "limit": "50"]))
        let r = try JSONDecoder().decode(Items.self, from: d)
        var seen = Set<String>()
        return (r.total_count, r.items.filter { seen.insert($0.law_info.law_id).inserted }.map { row in
            SentenceHit(law: info(row), snippets: (row.sentences ?? []).prefix(2).map {
                $0.text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            })
        })
    }

    static func lawData(id: String) async throws -> Data {
        try await get(url("law_data/\(id)", ["response_format": "xml"]), timeout: 90)
    }
}

// MARK: - よく引く法令と、判例集での略し方

struct ShelfLaw: Hashable { let group: String, short: String, id: String, title: String }

enum Shelf {
    static let groups = ["六法", "行政", "はたらく", "くらし", "権利とお金"]
    static let laws: [ShelfLaw] = [
        .init(group: "六法", short: "憲法", id: "321CONSTITUTION", title: "日本国憲法"),
        .init(group: "六法", short: "民法", id: "129AC0000000089", title: "民法"),
        .init(group: "六法", short: "刑法", id: "140AC0000000045", title: "刑法"),
        .init(group: "六法", short: "商法", id: "132AC0000000048", title: "商法"),
        .init(group: "六法", short: "会社法", id: "417AC0000000086", title: "会社法"),
        .init(group: "六法", short: "民訴法", id: "408AC0000000109", title: "民事訴訟法"),
        .init(group: "六法", short: "刑訴法", id: "323AC0000000131", title: "刑事訴訟法"),
        .init(group: "行政", short: "行訴法", id: "337AC0000000139", title: "行政事件訴訟法"),
        .init(group: "行政", short: "行手法", id: "405AC0000000088", title: "行政手続法"),
        .init(group: "行政", short: "国賠法", id: "322AC0000000125", title: "国家賠償法"),
        .init(group: "行政", short: "地方自治法", id: "322AC0000000067", title: "地方自治法"),
        .init(group: "行政", short: "個人情報保護法", id: "415AC0000000057", title: "個人情報の保護に関する法律"),
        .init(group: "はたらく", short: "労基法", id: "322AC0000000049", title: "労働基準法"),
        .init(group: "はたらく", short: "労契法", id: "419AC0000000128", title: "労働契約法"),
        .init(group: "はたらく", short: "労組法", id: "324AC0000000174", title: "労働組合法"),
        .init(group: "くらし", short: "借地借家法", id: "403AC0000000090", title: "借地借家法"),
        .init(group: "くらし", short: "消費者契約法", id: "412AC0000000061", title: "消費者契約法"),
        .init(group: "くらし", short: "特商法", id: "351AC0000000057", title: "特定商取引に関する法律"),
        .init(group: "くらし", short: "道交法", id: "335AC0000000105", title: "道路交通法"),
        .init(group: "くらし", short: "軽犯罪法", id: "323AC0000000039", title: "軽犯罪法"),
        .init(group: "くらし", short: "少年法", id: "323AC0000000168", title: "少年法"),
        .init(group: "くらし", short: "戸籍法", id: "322AC0000000224", title: "戸籍法"),
        .init(group: "権利とお金", short: "著作権法", id: "345AC0000000048", title: "著作権法"),
        .init(group: "権利とお金", short: "特許法", id: "334AC0000000121", title: "特許法"),
        .init(group: "権利とお金", short: "独禁法", id: "322AC0000000054", title: "私的独占の禁止及び公正取引の確保に関する法律"),
        .init(group: "権利とお金", short: "破産法", id: "416AC0000000075", title: "破産法"),
        .init(group: "権利とお金", short: "民執法", id: "354AC0000000004", title: "民事執行法"),
        .init(group: "権利とお金", short: "所得税法", id: "340AC0000000033", title: "所得税法"),
    ]

    static func find(_ name: String) -> ShelfLaw? { laws.first { $0.short == name || $0.title == name } }

    /// 判例集での略し方や昔の書き方 → いまの題名（中身が同じ法律のまま名前だけ変わったものも）
    private static let aliases: [String: String] = [
        "刑訴規則": "刑事訴訟規則", "民訴規則": "民事訴訟規則", "公選法": "公職選挙法", "新刑訴法": "刑事訴訟法", "新少年法": "少年法",
        "日本國憲法": "日本国憲法", "覚せい剤取締法": "覚醒剤取締法", "宅建業法": "宅地建物取引業法", "自賠法": "自動車損害賠償保障法",
        "国公法": "国家公務員法", "地公法": "地方公務員法", "廃棄物処理法": "廃棄物の処理及び清掃に関する法律",
        "貸金業の規制等に関する法律": "貸金業法", "外国為替及び外国貿易管理法": "外国為替及び外国貿易法",
        "出入国管理令": "出入国管理及び難民認定法", "区分所有法": "建物の区分所有等に関する法律",
        "埋葬等に関する法律": "墓地、埋葬等に関する法律",
    ]
    static func canonical(_ name: String) -> String { find(name)?.title ?? aliases[name] ?? name }

    /// 同じ名前のまま全面的に作りかえられた法律と、いまの法律が動きだした日。
    /// これより前の判例に出てくる条の番号は、いまの法律とは別のもの
    private static let renewed: [String: Int] = [
        "民事訴訟法": 1998_01_01, "民事訴訟規則": 1998_01_01, "刑事訴訟法": 1949_01_01, "刑事訴訟規則": 1949_01_01, "少年法": 1949_01_01,
        "労働組合法": 1949_06_10, "破産法": 2005_01_01, "会社更生法": 2003_04_01, "不動産登記法": 2005_03_07, "行政不服審査法": 2016_04_01,
        "特許法": 1960_04_01, "実用新案法": 1960_04_01, "意匠法": 1960_04_01, "商標法": 1960_04_01, "著作権法": 1971_01_01,
        "所得税法": 1965_04_01, "法人税法": 1965_04_01, "国税徴収法": 1960_01_01, "関税法": 1954_07_01, "酒税法": 1953_03_01, "地方税法": 1950_07_31,
    ]
    static func isFormer(_ name: String, on date: Int) -> Bool { renewed[canonical(name)].map { date < $0 } ?? false }

    /// 判例をさがすときの名前。判決文では略称と正式名の両方が使われる
    static func courtNames(_ law: LawInfo) -> [String] {
        if law.id == "321CONSTITUTION" { return ["憲法"] }
        let known = laws.first { $0.id == law.id }      // 独禁法は e-Gov の題名が長いので、棚の名前を使う
        var out = [known?.title ?? law.title]
        if let s = known?.short, s != out[0] { out.insert(s, at: 0) }
        for a in law.abbrev.components(separatedBy: ",") where !a.isEmpty && !out.contains(a) && out.count < 3 { out.append(a) }
        return out
    }
}
