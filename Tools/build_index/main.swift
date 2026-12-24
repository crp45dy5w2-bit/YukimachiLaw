// cases.jsonl（extract_cases.py が出したもの）から、アプリに入れる索引 cases.sqlite を作る。
// 参照法条の読みとりは、アプリと同じ LawRef.parse を使う。
// 使い方: Tools/build_index.sh を見てください。
import Foundation
import SQLite3

let input = CommandLine.arguments[1], output = CommandLine.arguments[2]

struct Day: Decodable { let era: String; let year: Int; let month: Int; let day: Int }
struct Row: Decodable {
    let lawsuit_id: String, trial_type: String, date: Day
    let case_number, case_name, court_name, result_type, result, article_info: String?
    let original_court_name, original_case_number, gist, case_gist, ref_law: String?
}
let eras = ["Meiji": ("明治", 1867), "Taisho": ("大正", 1911), "Showa": ("昭和", 1925), "Heisei": ("平成", 1988), "Reiwa": ("令和", 2018)]
/// 種類 → 足しあわせる値、ページの種類、呼び名、代表にする順
let types: [String: (bit: Int, page: String, name: String)] = [
    "SupremeCourt": (1, "detail2", "最高裁判例"), "HighCourt": (2, "detail3", "高裁判例"),
    "LowerCourt": (4, "detail4", "下級裁裁判例"), "AdministrativeCase": (8, "detail5", "行政事件裁判例"),
    "LaborCase": (16, "detail6", "労働事件裁判例"), "IPCase": (32, "detail7", "知的財産裁判例"),
]
func fail(_ m: String) -> Never { FileHandle.standardError.write(Data((m + "\n").utf8)); exit(1) }

// 同じ判決が複数の判例集に載っているので、ひとつにまとめる
var cases: [Int: [Row]] = [:]
let decoder = JSONDecoder()
var unread = 0
for line in try Data(contentsOf: URL(fileURLWithPath: input)).split(separator: 0x0A) {
    guard let r = try? decoder.decode(Row.self, from: line), let id = Int(r.lawsuit_id), types[r.trial_type] != nil, eras[r.date.era] != nil else { unread += 1; continue }
    cases[id, default: []].append(r)
}

try? FileManager.default.removeItem(atPath: output)
var db: OpaquePointer?
guard sqlite3_open(output, &db) == SQLITE_OK else { fail("開けません: \(output)") }
func run(_ s: String) { if sqlite3_exec(db, s, nil, nil, nil) != SQLITE_OK { fail(String(cString: sqlite3_errmsg(db)) + "\n" + s) } }
run("""
PRAGMA journal_mode=OFF; PRAGMA synchronous=OFF;
CREATE TABLE cases(id INTEGER PRIMARY KEY, kinds INTEGER, page TEXT, collection TEXT, number TEXT, name TEXT, date INTEGER, datetext TEXT,
  court TEXT, result TEXT, gist TEXT, summary TEXT, reflaw TEXT, cite TEXT, origin TEXT);
CREATE TABLE refs(law TEXT, num TEXT, id INTEGER, PRIMARY KEY(law, num, id)) WITHOUT ROWID;
BEGIN;
""")
func prepare(_ s: String) -> OpaquePointer { var p: OpaquePointer?; if sqlite3_prepare_v2(db, s, -1, &p, nil) != SQLITE_OK { fail(s) }; return p! }
let addCase = prepare("INSERT INTO cases VALUES(\((0..<15).map { _ in "?" }.joined(separator: ",")))")
let addRef = prepare("INSERT OR IGNORE INTO refs VALUES(?,?,?)")
let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
func insert(_ p: OpaquePointer, _ v: [Any]) {
    for (i, a) in v.enumerated() {
        if let n = a as? Int { sqlite3_bind_int64(p, Int32(i + 1), Int64(n)) } else { sqlite3_bind_text(p, Int32(i + 1), a as! String, -1, copy) }
    }
    if sqlite3_step(p) != SQLITE_DONE { fail(String(cString: sqlite3_errmsg(db))) }
    sqlite3_reset(p)
}

var laws: [String: Int] = [:], withRef = 0, noParse: [String] = [], refs = 0
for (id, group) in cases {
    let g = group.sorted { types[$0.trial_type]!.bit < types[$1.trial_type]!.bit }
    let first = g[0], t = types[first.trial_type]!, e = eras[first.date.era]!
    func pick(_ k: KeyPath<Row, String?>) -> String {
        (g.lazy.compactMap { $0[keyPath: k] }.first { !$0.isEmpty } ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let ref = pick(\.ref_law), y = first.date.year
    insert(addCase, [
        id, g.reduce(0) { $0 | types[$1.trial_type]!.bit }, t.page, t.name, pick(\.case_number),
        pick(\.case_name).isEmpty ? "（事件名なし）" : pick(\.case_name),
        (e.1 + y) * 10000 + first.date.month * 100 + first.date.day, "\(e.0)\(y == 1 ? "元" : String(y))年\(first.date.month)月\(first.date.day)日",
        pick(\.court_name), [pick(\.result_type), pick(\.result)].filter { !$0.isEmpty }.joined(separator: "・"),
        pick(\.gist), pick(\.case_gist), ref, pick(\.article_info),
        [pick(\.original_court_name), pick(\.original_case_number)].filter { !$0.isEmpty }.joined(separator: "　"),
    ])
    guard !ref.isEmpty else { continue }
    withRef += 1
    let parsed = LawRef.parse(ref, on: (e.1 + y) * 10000 + first.date.month * 100 + first.date.day)
    if parsed.isEmpty { noParse.append(ref) }
    for r in parsed { let l = Shelf.canonical(r.law); insert(addRef, [l, r.num, id]); laws[l, default: 0] += 1; refs += 1 }
}
run("COMMIT; CREATE INDEX bydate ON cases(date); ANALYZE; VACUUM;")
sqlite3_close(db)
print("判例 \(cases.count)、読めない行 \(unread)、参照法条あり \(withRef)、そこから条を読めなかったもの \(noParse.count)、つながり \(refs)")
print("多い法令:", laws.sorted { $0.value > $1.value }.prefix(90).map { "\($0.key) \($0.value)" }.joined(separator: "、"))
print("読めなかった例:", noParse.prefix(25).map { $0.replacingOccurrences(of: "\n", with: "/").prefix(60) }.joined(separator: " ｜ "))
