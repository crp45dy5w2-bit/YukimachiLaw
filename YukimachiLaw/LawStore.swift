import SwiftUI

/// しおり。条文か判例のどちらか
struct Bookmark: Codable, Hashable, Identifiable {
    var law: LawInfo?
    var num: String?
    var caption: String?
    var precedent: CaseRow?
    var id: String { precedent.map { "case-\($0.id)" } ?? "law-\(law?.id ?? "")-\(num ?? "")" }
}

/// 判例をどこからさがすか
enum CasePlace: String, CaseIterable { case local = "手もと", site = "裁判所のサイト" }

enum SearchMode: String, CaseIterable { case title = "法令名", words = "条文", cases = "判例" }

/// 判例を何でさがしたか
enum CaseSource: Equatable {
    case article(law: LawInfo, num: String, caption: String)
    case words(String)

    var title: String {
        switch self {
        case .article(let law, let num, _): (Shelf.courtNames(law).first ?? law.title) + Numerals.courtStyle(num)
        case .words(let w): "「\(w)」"
        }
    }
}

@MainActor
final class LawStore: ObservableObject {
    // 条文
    @Published private(set) var law: LawText?
    @Published private(set) var lawBusy = false
    @Published var lawMessage: String?
    @Published private(set) var savedOn: Date?       // ネットにつながらず、保存してある条文を出しているとき
    @Published var selected: Int?
    @Published private(set) var jump = Jump(id: 0, tick: 0)
    /// 条文のことばで見つけた法令を開いたあと、その中でさがすことば
    @Published var findRequest: String?
    struct Jump: Equatable { var id: Int, tick: Int }

    // さがす
    @Published private(set) var lawHits: [LawInfo]?
    @Published private(set) var wordHits: [SentenceHit]?
    @Published private(set) var wordTotal = 0
    @Published private(set) var searchBusy = false
    @Published private(set) var searchMessage: String?

    // 判例
    @Published private(set) var source: CaseSource?
    @Published private(set) var kind = CourtKind(rawValue: UserDefaults.standard.string(forKey: "courtKind") ?? "") ?? .supreme
    @Published private(set) var place = CasePlace.local
    /// アプリに入っている判例の索引
    let index = Bundle.main.path(forResource: "cases", ofType: "sqlite").flatMap { CaseIndex(path: $0) }
    @Published var refine = ""
    @Published private(set) var cases = CaseList()
    @Published private(set) var caseBusy = false
    @Published private(set) var caseMessage: String?
    @Published private(set) var tooMany = false
    @Published private(set) var openCase: CaseRow?
    @Published private(set) var detail: CaseDetail?
    @Published private(set) var detailMessage: String?
    @Published private(set) var pdf: Data?
    @Published private(set) var pdfBusy = false

    // 手もとに残すもの
    @Published private(set) var bookmarks: [Bookmark] = []
    @Published private(set) var recents: [LawInfo] = []

    private var words = ""
    private var lawTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var caseTask: Task<Void, Never>?
    private var detailTask: Task<Void, Never>?
    private var pdfTask: Task<Void, Never>?
    private var listCache: [URL: CaseList] = [:]
    private var detailCache: [String: CaseDetail] = [:]

    private let folder: URL = {
        let f = URL.applicationSupportDirectory.appending(path: "YukimachiLaw")
        try? FileManager.default.createDirectory(at: f.appending(path: "laws"), withIntermediateDirectories: true)
        return f
    }()

    init() {
        bookmarks = load("bookmarks.json") ?? []
        recents = load("recents.json") ?? []
        let d = UserDefaults.standard
        open(id: d.string(forKey: "lastLaw") ?? "321CONSTITUTION", num: d.string(forKey: "lastArticle"), quietly: true)
    }

    private func load<T: Decodable>(_ name: String) -> T? {
        (try? Data(contentsOf: folder.appending(path: name))).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    private func save<T: Encodable>(_ v: T, _ name: String) {
        try? JSONEncoder().encode(v).write(to: folder.appending(path: name), options: .atomic)
    }

    // MARK: 条文をひらく

    /// quietly = 判例はまださがさない（起動したときなど）
    func open(id: String, num: String? = nil, quietly: Bool = false) {
        closePDF()
        if let law, law.info.id == id {
            lawTask?.cancel(); lawBusy = false; lawMessage = nil
            if let num { go(num, quietly: quietly) }
            return
        }
        lawTask?.cancel()
        lawBusy = true
        lawMessage = nil
        let file = folder.appending(path: "laws/\(id).xml")
        lawTask = Task {
            do {
                let (text, saved) = try await Self.fetch(id: id, file: file)
                guard !Task.isCancelled else { return }
                law = text
                savedOn = saved
                selected = nil
                lawBusy = false
                UserDefaults.standard.set(id, forKey: "lastLaw")
                recents.removeAll { $0.id == id }
                recents.insert(text.info, at: 0)
                recents = Array(recents.prefix(8))
                save(recents, "recents.json")
                if let num { go(num, quietly: quietly) } else { scroll(to: 0) }
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                lawBusy = false
                lawMessage = error.localizedDescription
            }
        }
    }

    /// 半日以内に取った条文はそれを使い、つながらないときは古いものでも出す
    nonisolated private static func fetch(id: String, file: URL) async throws -> (LawText, Date?) {
        let made = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        if let made, -made.timeIntervalSinceNow < 12 * 3600, let d = try? Data(contentsOf: file), let t = try? LawParser.parse(d) {
            return (t, nil)
        }
        do {
            let d = try await EGov.lawData(id: id)
            let t = try LawParser.parse(d)
            try? d.write(to: file, options: .atomic)
            return (t, nil)
        } catch {
            if error is CancellationError { throw error }
            if let made, let d = try? Data(contentsOf: file), let t = try? LawParser.parse(d) { return (t, made) }
            throw error
        }
    }

    func open(_ h: SentenceHit) {
        findRequest = words
        open(id: h.law.id)
    }

    func scroll(to id: Int) { jump = Jump(id: id, tick: jump.tick + 1) }

    func go(_ num: String, quietly: Bool = false) {
        guard let b = law?.article(num) else {
            lawMessage = "\(law?.info.title ?? "")に、第\(num.replacingOccurrences(of: "_", with: "条の"))\(num.contains("_") ? "" : "条")は見つかりませんでした。"
            return
        }
        lawMessage = nil
        select(b, quietly: quietly)
        scroll(to: b.id)
    }

    /// 条をえらぶと、その条の出てくる判例をさがす
    func select(_ b: LawBlock, quietly: Bool = false) {
        guard let law, b.kind == .article else { return }
        selected = b.id
        guard !b.suppl, !b.num.contains(":") else { return }
        UserDefaults.standard.set(b.num, forKey: "lastArticle")
        let s = CaseSource.article(law: law.info, num: b.num, caption: b.caption)
        // 判例を読みながら参照法条をたどっているときは、もとの判例の一覧を残す
        if quietly && openCase != nil { return }
        guard s != source else { openCase = nil; return }
        source = s
        place = index == nil ? .site : .local
        refine = ""
        if quietly && place == .site { cases = CaseList(); caseMessage = nil; tooMany = false } else { searchCases() }
    }

    /// 参照法条から条文へ
    func follow(_ r: LawRef) {
        let name = Shelf.canonical(r.law)
        if let s = Shelf.find(name) { return open(id: s.id, num: r.num, quietly: true) }
        closePDF()
        lawTask?.cancel()
        lawBusy = true
        lawMessage = nil
        lawTask = Task {
            do {
                let hit = try await EGov.search(title: name).first {
                    $0.title == name || $0.abbrev.components(separatedBy: ",").contains(name)
                }
                guard !Task.isCancelled else { return }
                guard let hit else { throw LawError.notFound(r.law) }
                open(id: hit.id, num: r.num, quietly: true)
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                lawBusy = false
                lawMessage = error.localizedDescription
            }
        }
    }

    // MARK: 法令をさがす

    func clearSearch() {
        searchTask?.cancel()
        searchBusy = false
        lawHits = nil; wordHits = nil; searchMessage = nil
    }

    func search(_ raw: String, _ mode: SearchMode) {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        clearSearch()
        guard !q.isEmpty else { return }
        if mode == .cases {
            // 裁判所の検索で掛けあわせられるのは2つの欄だけなので、2語めからは「しぼる」欄に移して見せる
            let w = q.split(whereSeparator: \.isWhitespace).map(String.init)
            source = .words(w[0])
            refine = w.dropFirst().joined(separator: " ")
            return searchCases()
        }
        searchBusy = true
        searchTask = Task {
            do {
                if mode == .title {
                    var hits = try await EGov.search(title: q)
                    // 「民訴法」のような略し方は、棚から足す
                    if let s = Shelf.find(q), !hits.contains(where: { $0.id == s.id }) {
                        hits.insert(LawInfo(id: s.id, title: s.title, number: ""), at: 0)
                    }
                    guard !Task.isCancelled else { return }
                    lawHits = hits
                } else {
                    let r = try await EGov.search(words: q)
                    guard !Task.isCancelled else { return }
                    words = q
                    wordTotal = r.total
                    wordHits = r.hits
                }
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                searchMessage = error.localizedDescription
            }
            searchBusy = false
        }
    }

    // MARK: 判例をさがす

    private var queries: (any: String, also: String)? {
        switch source {
        case .article(let law, let num, _):
            return (Shelf.courtNames(law).map { $0 + Numerals.courtStyle(num) }.joined(separator: " "),
                    refine.trimmingCharacters(in: .whitespaces))
        case .words(let w):
            return (w, refine.trimmingCharacters(in: .whitespaces))
        case nil: return nil
        }
    }

    /// 手もとの索引を条で引いているとき。参照法条は最高裁の判例にしかついていないので、種類では絞らない
    var byArticle: Bool { if place == .local, index != nil, case .article = source { true } else { false } }

    var searchPage: URL? { queries.map { Courts.searchURL(any: $0.any, also: $0.also, kind: kind) } }

    func setKind(_ k: CourtKind) {
        kind = k
        UserDefaults.standard.set(k.rawValue, forKey: "courtKind")
        if source != nil { searchCases() }
    }

    func setPlace(_ p: CasePlace) {
        place = p
        if source != nil { searchCases() }
    }

    func searchCases(more: Bool = false) {
        guard let q = queries else { return }
        openCase = nil
        caseTask?.cancel()
        if !more { cases = CaseList() }
        caseMessage = nil
        tooMany = false
        let offset = more ? cases.rows.count : 0
        if place == .local, let index, let source {
            caseBusy = false
            let r: CaseList
            switch source {
            case .article(let law, let num, _): r = index.search(laws: [Shelf.canonical(Shelf.laws.first { $0.id == law.id }?.short ?? law.title)], num: num, also: q.also, kind: .all, offset: offset)
            case .words(let w): r = index.search(words: w, also: q.also, kind: kind, offset: offset)
            }
            return take(r, more: more)
        }
        let url = Courts.searchURL(any: q.any, also: q.also, kind: kind, offset: offset)
        if let hit = listCache[url] {
            caseBusy = false
            return take(hit, more: more)
        }
        caseBusy = true
        let kind = kind
        caseTask = Task {
            do {
                // 条を続けて押したときに、裁判所へ何度も聞きに行かない
                try await Task.sleep(for: .milliseconds(350))
                let r = try await Courts.search(any: q.any, also: q.also, kind: kind, offset: offset)
                guard !Task.isCancelled else { return }
                listCache[url] = r
                take(r, more: more)
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                if case CourtError.tooMany = error { tooMany = true }
                caseMessage = error.localizedDescription
            }
            caseBusy = false
        }
    }

    private func take(_ r: CaseList, more: Bool) {
        cases.total = r.total
        let have = Set(cases.rows.map(\.id))
        cases.rows += r.rows.filter { !have.contains($0.id) }
        if cases.rows.isEmpty { caseMessage = kind == .all || byArticle ? (place == .local ? "手もとの索引には見つかりませんでした。「裁判所のサイト」なら、判決の本文や新しい判例までさがせます。"
                                                       : "あてはまる判例は、裁判所のサイトには載っていませんでした。")
                : "「\(kind.rawValue)」では見つかりませんでした。上の「すべて」でもさがせます。" }
    }

    /// 多すぎるときに、しぼるためのことばの候補
    var refineHints: [String] {
        guard case .article(let law, _, let caption) = source else { return [] }
        var out = caption.trimmingCharacters(in: CharacterSet(charactersIn: "（）"))
            .replacingOccurrences(of: "による|に関する|に対する|における|及び|又は|の|等|、|と|を", with: "\n", options: .regularExpression)
            .components(separatedBy: "\n").filter { $0.count >= 2 && $0.count <= 8 }
        switch Shelf.find(law.title)?.short {
        case "民法": out += ["過失相殺", "慰謝料", "名誉毀損", "使用者責任", "信義則", "権利の濫用"]
        case "憲法": out += ["表現の自由", "公共の福祉", "選挙", "政教分離", "財産権"]
        case "刑法": out += ["正当防衛", "共同正犯", "因果関係", "責任能力", "未必の故意"]
        case "刑訴法": out += ["違法収集証拠", "自白", "職務質問", "量刑不当", "再審"]
        case "民訴法": out += ["当事者適格", "確認の利益", "既判力", "文書提出命令"]
        case "労基法", "労契法": out += ["就業規則", "割増賃金", "解雇権", "配転"]
        default: break
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }

    // MARK: 判例をひらく

    func show(_ c: CaseRow) {
        openCase = c
        detailMessage = nil
        detailTask?.cancel()
        detail = detailCache[c.id] ?? index?.detail(c.id)
        guard detail == nil else { return }
        detailTask = Task {
            do {
                let d = try await Courts.detail(c)
                guard !Task.isCancelled else { return }
                detailCache[c.id] = d
                detail = d
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                detailMessage = error.localizedDescription
            }
        }
    }

    func closeCase() { openCase = nil }

    func openPDF(_ url: URL) {
        pdfTask?.cancel()
        pdf = nil
        pdfBusy = true
        pdfTask = Task {
            do {
                let d = try await EGov.get(url, timeout: 90)
                guard !Task.isCancelled else { return }
                pdf = d
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                detailMessage = error.localizedDescription
            }
            pdfBusy = false
        }
    }

    func closePDF() {
        pdfTask?.cancel()
        pdf = nil
        pdfBusy = false
    }

    // MARK: しおり

    func mark(for b: LawBlock) -> Bookmark { Bookmark(law: law?.info, num: b.num, caption: b.caption) }
    func isMarked(_ m: Bookmark) -> Bool { bookmarks.contains { $0.id == m.id } }

    func toggle(_ m: Bookmark) {
        if isMarked(m) { bookmarks.removeAll { $0.id == m.id } } else { bookmarks.insert(m, at: 0) }
        save(bookmarks, "bookmarks.json")
    }

    func open(_ m: Bookmark) {
        if let c = m.precedent { show(c) }
        else if let l = m.law { open(id: l.id, num: m.num) }
    }
}
