import PDFKit
import SwiftUI

/// 右：判例
struct CasePane: View {
    @ObservedObject var store: LawStore
    @Environment(\.night) private var night
    @AppStorage("fontSize") private var size = 15.0

    private var p: Palette { Palette(night: night) }

    var body: some View {
        if let c = store.openCase { page(c) } else { list }
    }

    // MARK: 一覧

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(store.source.map { "\($0.title) の判例" } ?? "判例")
                        .font(.mincho(16).weight(.semibold)).foregroundStyle(p.ink).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 4)
                    if store.cases.total > 0 { Text("\(store.cases.total)件").font(.mincho(12)).foregroundStyle(p.icon) }
                    if let u = store.searchPage {
                        Link(destination: u) { Image(systemName: "safari").font(.system(size: 13)).foregroundStyle(p.icon) }
                            .help("裁判所ウェブサイトの検索結果をひらく").accessibilityLabel("裁判所の検索結果をひらく")
                    }
                }
                if store.index != nil {
                    Picker("", selection: Binding(get: { store.place }, set: { store.setPlace($0) })) {
                        ForEach(CasePlace.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    .help("手もと：参照法条・要旨から、すぐ。裁判所のサイト：判決の本文と新しい判例も（10秒ほど）")
                }
                if store.byArticle {
                    Text("最高裁の判例のうち、参照法条にこの条があるもの").font(.mincho(11)).foregroundStyle(p.icon)
                } else {
                    Flow(spacing: 5) {
                        ForEach(CourtKind.allCases) { k in
                            Chip(text: k.rawValue, on: store.kind == k) { store.setKind(k) }
                        }
                    }
                }
                HStack(spacing: 6) {
                    Image(systemName: "line.3.horizontal.decrease").font(.system(size: 11)).foregroundStyle(p.icon)
                    TextField("", text: $store.refine, prompt: Text("ことばでしぼる（空白で区切ると、どれか）").foregroundColor(p.iconWeak))
                        .textFieldStyle(.plain).font(.mincho(12)).foregroundStyle(p.ink)
                        .onSubmit { store.searchCases() }
                    if !store.refine.isEmpty {
                        Button { store.refine = ""; store.searchCases() } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(p.iconWeak)
                        }
                        .buttonStyle(.plain).focusable(false).help("しぼるのをやめる").accessibilityLabel("しぼるのをやめる")
                    }
                }
                .padding(.horizontal, 10).frame(height: 26)
                .background(p.selectedFill, in: Capsule())
                .disabled(store.source == nil)
            }
            .padding(16)
            Rectangle().fill(p.divider).frame(height: 1)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if store.source == nil || (store.cases.rows.isEmpty && !store.caseBusy && store.caseMessage == nil) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("条の番号を押すと、その条が出てくる判例をここに並べます。")
                            if store.source != nil {
                                Button("この条の判例をさがす") { store.searchCases() }
                            }
                        }
                        .font(.mincho(13)).foregroundStyle(p.icon).padding(16)
                    }
                    if let m = store.caseMessage {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(m).font(.mincho(13)).foregroundStyle(p.ink).lineSpacing(4)
                                .fixedSize(horizontal: false, vertical: true)
                            if store.tooMany {
                                Flow(spacing: 6) {
                                    ForEach(store.refineHints, id: \.self) { h in
                                        Chip(text: h, on: false) { store.refine = h; store.searchCases() }
                                    }
                                }
                            }
                        }
                        .padding(16)
                    }
                    ForEach(store.cases.rows) { c in row(c) }
                    if store.caseBusy {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("裁判所に聞いています（10秒ほど）").font(.mincho(12)).foregroundStyle(p.icon)
                        }
                        .padding(16)
                    } else if !store.cases.rows.isEmpty && store.cases.rows.count < store.cases.total {
                        Button("つづきを見る") { store.searchCases(more: true) }.padding(16)
                    }
                    if store.place == .local, let i = store.index, !store.cases.rows.isEmpty || store.caseMessage != nil {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("手もとの索引は \(i.latest) までの\(i.count)件。\(store.byArticle ? "高裁や地裁、もっと新しい判例は、裁判所のサイトでさがせます。" : "事件名と要旨からさがしています。判決の本文は、裁判所のサイトでさがせます。")")
                                .font(.mincho(11)).foregroundStyle(p.icon).lineSpacing(3)
                            Button("裁判所のサイトでもさがす") { store.setPlace(.site) }
                        }
                        .padding(16)
                    }
                }
            }
        }
    }

    private func row(_ c: CaseRow) -> some View {
        Button { store.show(c) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(c.name).font(.mincho(14).weight(.semibold)).foregroundStyle(p.ink)
                    .lineLimit(2).multilineTextAlignment(.leading)
                Text([c.court, c.date].joined(separator: "　")).font(.mincho(11.5)).foregroundStyle(p.icon)
                Text([c.number, c.result].filter { !$0.isEmpty }.joined(separator: "　")).font(.mincho(11)).foregroundStyle(p.icon)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .overlay(alignment: .bottom) { Rectangle().fill(p.divider).frame(height: 0.5).padding(.horizontal, 16) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
    }

    // MARK: ひとつの判例

    private func page(_ c: CaseRow) -> some View {
        let m = Bookmark(precedent: c)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                Button { store.closeCase() } label: {
                    HStack(spacing: 4) { Image(systemName: "chevron.left"); Text("判例の一覧") }
                        .font(.mincho(12)).foregroundStyle(p.icon).contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false)
                Spacer()
                Button { store.toggle(m) } label: {
                    Image(systemName: store.isMarked(m) ? "bookmark.fill" : "bookmark").font(.system(size: 13))
                        .foregroundStyle(store.isMarked(m) ? p.accent : p.icon)
                }
                .buttonStyle(.plain).focusable(false)
                .help(store.isMarked(m) ? "しおりを外す" : "しおりをはさむ").accessibilityLabel("しおり")
                Link(destination: c.url) { Image(systemName: "safari").font(.system(size: 13)).foregroundStyle(p.icon) }
                    .help("裁判所ウェブサイトでひらく").accessibilityLabel("裁判所ウェブサイトでひらく")
            }
            .padding(16)
            Rectangle().fill(p.divider).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(c.name).font(.mincho(18).weight(.semibold)).foregroundStyle(p.ink)
                        Text("\(c.court)　\(c.date)").font(.mincho(12)).foregroundStyle(p.icon)
                        Text([c.number, c.result].filter { !$0.isEmpty }.joined(separator: "　")).font(.mincho(12)).foregroundStyle(p.icon)
                    }
                    .textSelection(.enabled)
                    if let d = store.detail { facts(d, c.day) }
                    else if store.detailMessage == nil { ProgressView().controlSize(.small) }
                    if let e = store.detailMessage {
                        Text(e).font(.mincho(13)).foregroundStyle(p.icon)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
        }
    }

    private static let shown: Set<String> = ["事件番号", "事件名", "裁判年月日", "法廷名", "裁判所名", "裁判種別", "結果", "判示事項", "裁判要旨", "参照法条"]

    @ViewBuilder
    private func facts(_ d: CaseDetail, _ day: Int) -> some View {
        if let u = d.pdf {
            Button { store.openPDF(u) } label: {
                HStack(spacing: 6) {
                    if store.pdfBusy { ProgressView().controlSize(.mini) } else { Image(systemName: "doc.text") }
                    Text("判決の全文を読む")
                }
                .font(.mincho(13)).foregroundStyle(p.ink)
                .frame(maxWidth: .infinity).frame(height: 32)
                .background(p.selectedFill, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
            }
            .buttonStyle(.plain).focusable(false)
        }
        ForEach(["判示事項", "裁判要旨"], id: \.self) { n in
            if !d[n].isEmpty {
                section(n) {
                    Text(d[n]).font(.mincho(size - 1)).foregroundStyle(p.ink).lineSpacing(size * 0.4)
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        if d["裁判要旨"].isEmpty {
            Text("この判例には、裁判所のまとめ（要旨）がついていません。全文を読んでください。")
                .font(.mincho(12)).foregroundStyle(p.icon)
        }
        if !d["参照法条"].isEmpty {
            let refs = LawRef.parse(d["参照法条"], on: day), now = refs.filter { !$0.law.hasPrefix("旧") }, old = refs.filter { $0.law.hasPrefix("旧") }
            section("参照法条") {
                if refs.isEmpty {
                    Text(d["参照法条"]).font(.mincho(13)).foregroundStyle(p.ink).textSelection(.enabled)
                } else {
                    if !now.isEmpty {
                        Flow(spacing: 6) { ForEach(now) { r in Chip(text: r.label, on: false) { store.follow(r) } } }
                        Text("押すと、いまの条文をひらきます。古い判例では、その後の改正で条の番号や中身が変わっていることがあります。")
                            .font(.mincho(11)).foregroundStyle(p.icon).lineSpacing(3)
                    }
                    if !old.isEmpty {
                        Text(old.map(\.label).joined(separator: "、")).font(.mincho(13)).foregroundStyle(p.ink).textSelection(.enabled)
                        Text("「旧」は、いまの法律に作りかえられる前のもので、条の番号がちがいます。")
                            .font(.mincho(11)).foregroundStyle(p.icon).lineSpacing(3)
                    }
                }
            }
        }
        let rest = d.fields.filter { !Self.shown.contains($0.name) }
        if !rest.isEmpty {
            section("そのほか") {
                ForEach(rest, id: \.self) { f in
                    Text("\(f.name)　\(f.value)").font(.mincho(12)).foregroundStyle(p.icon).textSelection(.enabled)
                }
            }
        }
    }

    private func section(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.mincho(12).weight(.semibold)).foregroundStyle(p.icon)
            content()
        }
    }
}

/// 判決の全文（PDF）
struct JudgmentView: View {
    let data: Data
    let title: String
    let close: () -> Void
    @Environment(\.night) private var night

    var body: some View {
        let p = Palette(night: night)
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.mincho(15).weight(.semibold)).foregroundStyle(p.ink).lineLimit(1)
                Spacer()
                Button(action: close) {
                    HStack(spacing: 4) { Image(systemName: "xmark"); Text("条文にもどる") }
                        .font(.mincho(12)).foregroundStyle(p.icon).contentShape(Rectangle())
                }
                .buttonStyle(.plain).focusable(false).keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 20).padding(.vertical, 14)
            PDFPage(data: data, night: night)
        }
    }

    private struct PDFPage: NSViewRepresentable {
        let data: Data
        let night: Bool
        func makeCoordinator() -> Coordinator { Coordinator() }
        final class Coordinator { var data: Data? }
        func makeNSView(context: Context) -> PDFView {
            let v = PDFView()
            v.autoScales = true
            v.displayMode = .singlePageContinuous
            return v
        }
        func updateNSView(_ v: PDFView, context: Context) {
            v.backgroundColor = night ? NSColor(red: 0.08, green: 0.10, blue: 0.17, alpha: 1) : NSColor(red: 0.93, green: 0.95, blue: 0.98, alpha: 1)
            if context.coordinator.data != data {
                context.coordinator.data = data
                v.document = PDFDocument(data: data)
            }
        }
    }
}
