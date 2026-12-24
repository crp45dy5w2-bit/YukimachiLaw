import SwiftUI

/// まんなか：条文
struct LawPane: View {
    @ObservedObject var store: LawStore
    @Environment(\.night) private var night
    @AppStorage("fontSize") private var size = 15.0
    @AppStorage("suppl") private var suppl = false
    @State private var find = ""
    @State private var term = ""            // return を押して確定したことば
    @State private var hits: [Int] = []
    @State private var hit = 0
    @FocusState.Binding var finding: Bool

    private var p: Palette { Palette(night: night) }

    var body: some View {
        VStack(spacing: 0) {
            if let law = store.law {
                header(law)
                Rectangle().fill(p.divider).frame(height: 1)
                if let m = store.lawMessage { note(m) }
                if let d = store.savedOn {
                    note("ネットにつながらないので、\(d.formatted(.dateTime.year().month().day().locale(Locale(identifier: "ja"))))に保存した条文を出しています。")
                }
                LawBody(id: law.info.id, revision: law.revisionDate, blocks: law.blocks, suppl: suppl, term: term, size: size,
                        selected: store.selected, marks: Set(store.bookmarks.filter { $0.law?.id == law.info.id }.compactMap(\.num)),
                        jump: store.jump, night: night,
                        select: { store.select($0) }, mark: { store.toggle(store.mark(for: $0)) })
                    .equatable()
            } else if let m = store.lawMessage {
                Spacer()
                Text(m).font(.mincho(14)).foregroundStyle(p.icon).padding(24)
                Button("もう一度ひらく") {
                    store.open(id: UserDefaults.standard.string(forKey: "lastLaw") ?? "321CONSTITUTION", quietly: true)
                }
                Spacer()
            } else {
                Spacer(); ProgressView().controlSize(.small); Spacer()
            }
        }
        .overlay { if store.lawBusy && store.law != nil { ProgressView().controlSize(.small).padding(14).background(p.panel, in: Circle()) } }
        .onChange(of: store.law?.info.id) { find = ""; term = ""; hits = []; takeRequest() }
        .onChange(of: store.findRequest) { if !store.lawBusy { takeRequest() } }
    }

    private func takeRequest() {
        guard let q = store.findRequest, let law = store.law else { return }
        store.findRequest = nil
        find = q
        term = ""
        submit(law)
    }

    private func note(_ s: String) -> some View {
        Text(s).font(.mincho(12)).foregroundStyle(p.icon)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24).padding(.vertical, 8)
            .background(p.selectedFill)
    }

    private func header(_ law: LawText) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(law.info.title).font(.mincho(22).weight(.semibold)).foregroundStyle(p.ink)
                    .lineLimit(2).minimumScaleFactor(0.6).textSelection(.enabled)
                Text(law.info.number).font(.mincho(11)).foregroundStyle(p.icon).lineLimit(1)
                Spacer(minLength: 0)
                Link(destination: URL(string: "https://laws.e-gov.go.jp/law/\(law.info.id)")!) {
                    Image(systemName: "safari").font(.system(size: 13)).foregroundStyle(p.icon)
                }
                .help("e-Gov 法令検索の原文をブラウザでひらく").accessibilityLabel("e-Gov の原文をひらく")
            }
            HStack(spacing: 8) {
                Text(asOf(law)).font(.mincho(11)).foregroundStyle(p.icon).help(law.amendedBy).lineLimit(1)
                Spacer(minLength: 8)
                Toggle("附則", isOn: $suppl).toggleStyle(.checkbox).font(.mincho(11)).foregroundStyle(p.icon)
                    .help("附則も下に出す")
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(p.icon)
                    TextField("", text: $find, prompt: Text("条の番号・ことば").foregroundColor(p.iconWeak))
                        .textFieldStyle(.plain).font(.mincho(12)).foregroundStyle(p.ink)
                        .focused($finding).onSubmit { submit(law) }
                    if !term.isEmpty {
                        Text(hits.isEmpty ? "なし" : "\(hit + 1)/\(hits.count)").font(.mincho(11)).foregroundStyle(p.icon).fixedSize()
                        step("chevron.up", "前へ", -1)
                        step("chevron.down", "次へ", 1)
                    }
                }
                .padding(.horizontal, 10).frame(width: 230, height: 26)
                .background(p.selectedFill, in: Capsule())
            }
        }
        .padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 12)
        .onChange(of: find) { if find.isEmpty { term = ""; hits = [] } }
    }

    private func asOf(_ law: LawText) -> String {
        let d = law.revisionDate.split(separator: "-").compactMap { Int($0) }
        return d.count == 3 ? "\(d[0])年\(d[1])月\(d[2])日 施行の条文" : ""
    }

    private func step(_ symbol: String, _ help: String, _ n: Int) -> some View {
        Button { move(n) } label: {
            Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(p.icon)
                .frame(width: 14, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).help(help).accessibilityLabel(help).disabled(hits.isEmpty)
    }

    private func submit(_ law: LawText) {
        let q = find.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        if let n = Numerals.articleNum(q) {
            term = ""; hits = []
            store.go(n)
        } else if q == term {
            move(1)
        } else {
            term = q
            hits = law.blocks.filter { (suppl || !$0.suppl) && $0.contains(q) }.map(\.id)
            hit = 0
            if let f = hits.first { store.scroll(to: f) }
        }
    }

    private func move(_ n: Int) {
        guard !hits.isEmpty else { return }
        hit = (hit + n + hits.count) % hits.count
        store.scroll(to: hits[hit])
    }

}

/// 条文の本文。判例が届いたときなどに描き直すと読んでいる場所がずれるので、
/// 条文に関わるものが変わったときだけ描き直す（.equatable() をつけて使う）
private struct LawBody: View, Equatable {
    let id: String
    let revision: String
    let blocks: [LawBlock]
    let suppl: Bool
    let term: String
    let size: Double
    let selected: Int?
    let marks: Set<String>
    let jump: LawStore.Jump
    let night: Bool
    let select: (LawBlock) -> Void
    let mark: (LawBlock) -> Void

    static func == (a: Self, b: Self) -> Bool {
        a.id == b.id && a.revision == b.revision && a.suppl == b.suppl && a.term == b.term && a.size == b.size
            && a.selected == b.selected && a.marks == b.marks && a.jump == b.jump && a.night == b.night
    }

    var body: some View {
        ScrollViewReader { proxy in
            // LazyVStack は、見えていない条の高さを見積もり直したときに読んでいる場所がずれるので、List（表）を使う
            List(suppl ? blocks : blocks.filter { !$0.suppl }) { b in
                BlockView(block: b, term: term, size: size, on: selected == b.id,
                          marked: b.kind == .article && !b.suppl && marks.contains(b.num),
                          select: { select(b) }, mark: { mark(b) })
                    .id(b.id)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                    .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 1)
            .id(id)
            .onChange(of: jump, initial: true) { _, j in
                // 遠くの条は、いちど近くまで行ってから位置を合わせる
                Task { @MainActor in
                    for wait in [0, 60, 160] {
                        try? await Task.sleep(for: .milliseconds(wait))
                        guard jump == j else { return }
                        proxy.scrollTo(j.id, anchor: .top)
                    }
                }
            }
        }
    }
}

/// 見出し・条・附則などの、ひとかたまり
private struct BlockView: View {
    let block: LawBlock
    let term: String
    let size: Double
    let on: Bool
    let marked: Bool
    let select: () -> Void
    let mark: () -> Void
    @Environment(\.night) private var night
    @State private var hover = false

    private var p: Palette { Palette(night: night) }

    var body: some View {
        switch block.kind {
        case .heading(let level):
            Text(lit(block.title))
                .font(.mincho(size + max(0, 4 - Double(level) * 1.3)).weight(.semibold)).foregroundStyle(p.ink)
                .padding(.leading, 12 + CGFloat(level) * 8).padding(.top, level == 0 ? 26 : 18).padding(.bottom, 6)
        case .loose:
            lines.padding(.horizontal, 12).padding(.vertical, 4)
        case .article:
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Button(action: select) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(lit(block.title)).font(.mincho(size).weight(.bold)).foregroundStyle(p.ink)
                            Text(lit(block.caption)).font(.mincho(size - 1)).foregroundStyle(p.icon)
                                .multilineTextAlignment(.leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).focusable(false)
                    .help(block.suppl ? "" : "この条の判例をさがす")
                    Spacer(minLength: 0)
                    if hover || on || marked {
                        if !block.suppl {
                            Button(action: select) {
                                Text("判例").font(.mincho(11)).foregroundStyle(p.icon)
                                    .padding(.horizontal, 9).frame(height: 20)
                                    .overlay(Capsule().stroke(p.divider)).contentShape(Capsule())
                            }
                            .buttonStyle(.plain).focusable(false).help("この条の判例をさがす")
                            Button(action: mark) {
                                Image(systemName: marked ? "bookmark.fill" : "bookmark").font(.system(size: 12))
                                    .foregroundStyle(marked ? p.accent : p.icon).frame(width: 18, height: 20).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).focusable(false)
                            .help(marked ? "しおりを外す" : "しおりをはさむ").accessibilityLabel(marked ? "しおりを外す" : "しおりをはさむ")
                        }
                    }
                }
                .frame(minHeight: 20)
                lines
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(on ? p.selectedFill : .clear, in: RoundedRectangle(cornerRadius: 8))
            .onHover { hover = $0 }
        }
    }

    private var lines: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(block.lines.enumerated()), id: \.offset) { _, l in
                if let cells = l.cells {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(Array(cells.enumerated()), id: \.offset) { _, c in
                            Text(lit(c)).font(.mincho(size - 2)).foregroundStyle(p.ink).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6).padding(.vertical, 3)
                        }
                    }
                    .overlay(alignment: .bottom) { Rectangle().fill(p.divider).frame(height: 0.5) }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: size * 0.6) {
                        if !l.label.isEmpty { Text(l.label).font(.mincho(size)).foregroundStyle(p.icon).fixedSize() }
                        Text(lit(l.text)).font(.mincho(size)).foregroundStyle(p.ink).lineSpacing(size * 0.42)
                            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.leading, CGFloat(l.indent) * size * 1.2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// さがしたことばに色をつける
    private func lit(_ s: String) -> AttributedString {
        var a = AttributedString(s)
        guard !term.isEmpty, s.contains(term) else { return a }
        var from = a.startIndex
        while from < a.endIndex, let r = a[from...].range(of: term) {
            a[r].backgroundColor = p.mark
            from = r.upperBound
        }
        return a
    }
}
