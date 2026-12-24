import Foundation
import SQLite3

/// アプリに入れてある判例の索引（cases.sqlite）。
/// 判例データセット（CC0、japanese-law-analysis/data_set）から Tools/build_index.sh で作る。
/// 判決の本文は入っていない。事件名・判示事項・裁判要旨・参照法条だけ。
final class CaseIndex {
    private var db: OpaquePointer?
    /// 索引に入っているいちばん新しい判例の日（令和6年…）と件数
    private(set) var latest = ""
    private(set) var count = 0

    /// 判例集の種類。ひとつの判決が複数に載ることがあるので、足しあわせて持つ
    static func bit(_ k: CourtKind) -> Int {
        switch k {
        case .all: 63
        case .supreme: 1
        case .high: 2
        case .lower: 4
        case .admin: 8
        case .labor: 16
        case .ip: 32
        }
    }

    init?(path: String) {
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            sqlite3_close(db)
            return nil
        }
        rows("SELECT datetext, (SELECT count(*) FROM cases) FROM cases ORDER BY date DESC LIMIT 1", []) {
            latest = Self.text($0, 0); count = Int(sqlite3_column_int64($0, 1))
        }
        if count == 0 { return nil }
    }

    deinit { sqlite3_close(db) }

    private static func text(_ s: OpaquePointer, _ i: Int32) -> String {
        sqlite3_column_text(s, i).map { String(cString: $0) } ?? ""
    }

    private func rows(_ sql: String, _ args: [Any], _ each: (OpaquePointer) -> Void) {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else { return }
        defer { sqlite3_finalize(s) }
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, a) in args.enumerated() {
            if let n = a as? Int { sqlite3_bind_int64(s, Int32(i + 1), Int64(n)) }
            else { sqlite3_bind_text(s, Int32(i + 1), "\(a)", -1, copy) }
        }
        while sqlite3_step(s) == SQLITE_ROW { each(s) }
    }

    /// laws と num があれば参照法条で、words があれば事件名と要旨のことばで。also は「どれか」で絞る（裁判所の検索と同じ約束）
    func search(laws: [String] = [], num: String = "", words: String = "", also: String, kind: CourtKind, offset: Int = 0) -> CaseList {
        var cond = ["kinds & ? != 0"], args: [Any] = [Self.bit(kind)]
        if !num.isEmpty {
            cond.append("id IN (SELECT id FROM refs WHERE num = ? AND law IN (\(laws.map { _ in "?" }.joined(separator: ","))))")
            args.append(num)
            args += laws as [Any]
        }
        for group in [words, also] {
            let w = group.split(whereSeparator: \.isWhitespace).map(String.init)
            guard !w.isEmpty else { continue }
            cond.append("(" + w.map { _ in "(instr(name, ?) OR instr(gist, ?) OR instr(summary, ?))" }.joined(separator: " OR ") + ")")
            for t in w { args += [t, t, t] as [Any] }
        }
        let from = "FROM cases WHERE " + cond.joined(separator: " AND ")
        var out = CaseList()
        rows("SELECT count(*) \(from)", args) { out.total = Int(sqlite3_column_int64($0, 0)) }
        // 要旨のついた判例（＝裁判所が大事だとして整理したもの）を先に、その中で新しい順
        rows("""
            SELECT id, page, collection, number, name, datetext, court, result \(from)
            ORDER BY summary = '', date DESC, id DESC LIMIT \(Courts.pageSize) OFFSET \(offset)
            """, args) { s in
            let c = (0..<8).map { Self.text(s, Int32($0)) }
            out.rows.append(CaseRow(id: c[0], page: c[1], collection: c[2], number: c[3], name: c[4], date: c[5], court: c[6], result: c[7]))
        }
        return out
    }

    func detail(_ id: String) -> CaseDetail? {
        var d: CaseDetail?
        rows("SELECT gist, summary, reflaw, cite, origin FROM cases WHERE id = ?", [Int(id) ?? 0]) { s in
            var x = CaseDetail()
            for (i, n) in ["判示事項", "裁判要旨", "参照法条", "判例集等巻・号・頁", "原審"].enumerated() {
                let v = Self.text(s, Int32(i))
                if !v.isEmpty { x.fields.append(.init(name: n, value: v)) }
            }
            x.pdf = URL(string: "https://www.courts.go.jp/assets/hanrei/hanrei-pdf-\(id).pdf")
            d = x
        }
        return d
    }
}
