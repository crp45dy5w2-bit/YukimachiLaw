import SwiftUI

@main
struct YukimachiLawApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = LawStore()
    @AppStorage("fontSize") private var size = 15.0
    @AppStorage("night") private var night = false

    var body: some Scene {
        Window("Yukimachi Law", id: "main") {
            LawScreen(store: store).frame(minWidth: 960, minHeight: 600)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 780)
        .commands {
            CommandGroup(after: .textEditing) {
                Button("法令や判例をさがす") { NotificationCenter.default.post(name: .focusSearch, object: nil) }.keyboardShortcut("l")
                Button("この法令の中でさがす") { NotificationCenter.default.post(name: .focusFind, object: nil) }.keyboardShortcut("f")
            }
            CommandGroup(before: .toolbar) {
                Button("文字を大きく") { size = min(24, size + 1) }.keyboardShortcut("+")
                Button("文字を小さく") { size = max(11, size - 1) }.keyboardShortcut("-")
                Button(night ? "昼にする" : "夜にする") { night.toggle() }.keyboardShortcut("d")
                Divider()
            }
        }
    }
}

extension Notification.Name {
    static let focusSearch = Notification.Name("focusSearch")
    static let focusFind = Notification.Name("focusFind")
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

extension Font {
    static func mincho(_ size: Double) -> Font { .custom("Hiragino Mincho ProN", size: size) }
}

extension Palette {
    var ink: Color { night ? Color(red: 0.88, green: 0.90, blue: 0.95) : Color(white: 0.16) }
    var accent: Color { night ? Color(red: 1.0, green: 0.78, blue: 0.48) : Color(red: 0.86, green: 0.50, blue: 0.18) }
    var mark: Color { night ? Color(red: 0.95, green: 0.72, blue: 0.35).opacity(0.38) : Color(red: 1.0, green: 0.86, blue: 0.50).opacity(0.7) }
    /// 長い文を読むので、町が透けない紙にする
    var paper: Color { night ? Color(red: 0.10, green: 0.12, blue: 0.19).opacity(0.96) : Color.white.opacity(0.96) }
}

struct LawScreen: View {
    @ObservedObject var store: LawStore
    @AppStorage("night") private var night = false
    @AppStorage("fontSize") private var size = 15.0
    @State private var query = ""
    @State private var mode = SearchMode.title
    @State private var tab = Tab.shelf
    @FocusState private var searching: Bool
    @FocusState private var finding: Bool
    enum Tab: String, CaseIterable { case shelf = "棚", contents = "目次", marks = "しおり" }

    private var p: Palette { Palette(night: night) }

    var body: some View {
        ZStack {
            LinearGradient(colors: night ? [Palette.nightSkyTop, Palette.nightSkyBottom] : [.white, Color(red: 0.89, green: 0.92, blue: 0.97)],
                           startPoint: .top, endPoint: .bottom)
            CityscapeView(night: night, level: 0.45)
            SnowView(strums: 0, night: night)

            HStack(spacing: 12) {
                side.frame(width: 236)
                sheet {
                    ZStack {
                        LawPane(store: store, finding: $finding)
                        if let d = store.pdf {
                            JudgmentView(data: d, title: store.openCase?.name ?? "判決の全文") { store.closePDF() }
                                .background(night ? Color(red: 0.10, green: 0.12, blue: 0.19) : .white)
                        }
                    }
                }
                sheet { CasePane(store: store) }.frame(width: 330)
            }
            .padding(.horizontal, 16).padding(.top, 34).padding(.bottom, 58)

            VStack {
                Spacer()
                HStack(spacing: 8) {
                    Text("条文：e-Gov 法令検索　　判例：裁判所ウェブサイト　　法律相談のかわりにはなりません")
                        .font(.mincho(10)).foregroundStyle(p.icon)
                        .padding(.horizontal, 10).padding(.vertical, 4).background(p.panel, in: Capsule())
                    Spacer()
                    RoundButton(symbol: "textformat.size.smaller", help: "文字を小さく（⌘−）") { size = max(11, size - 1) }
                    RoundButton(symbol: "textformat.size.larger", help: "文字を大きく（⌘＋）") { size = min(24, size + 1) }
                    RoundButton(symbol: night ? "moon.stars" : "sun.max", help: night ? "昼にする" : "夜にする") { night.toggle() }
                }
                .padding(.horizontal, 16).padding(.bottom, 11)
            }
        }
        .ignoresSafeArea()
        .environment(\.night, night)
        .preferredColorScheme(night ? .dark : .light)
        .background(WindowSetup())
        .onReceive(NotificationCenter.default.publisher(for: .focusSearch)) { _ in searching = true }
        .onReceive(NotificationCenter.default.publisher(for: .focusFind)) { _ in finding = true }
    }

    private func sheet(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(p.paper)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(p.panelStroke))
    }

    // MARK: 左

    private var side: some View {
        sheet {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(p.icon)
                    TextField("", text: $query, prompt: Text(prompt).foregroundColor(p.iconWeak))
                        .textFieldStyle(.plain).font(.mincho(13)).foregroundStyle(p.ink)
                        .focused($searching).onSubmit { store.search(query, mode) }
                    if store.searchBusy { ProgressView().controlSize(.mini) }
                    else if !query.isEmpty {
                        Button { query = ""; store.clearSearch() } label: {
                            Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(p.iconWeak)
                        }
                        .buttonStyle(.plain).focusable(false).help("消す").accessibilityLabel("消す")
                    }
                }
                .padding(.horizontal, 10).frame(height: 30)
                .background(p.selectedFill, in: Capsule())
                HStack(spacing: 5) {
                    ForEach(SearchMode.allCases, id: \.self) { m in
                        Chip(text: m.rawValue, on: mode == m) {
                            mode = m
                            if query.isEmpty { searching = true } else { store.search(query, m) }
                        }
                    }
                }
                if store.lawHits != nil || store.wordHits != nil || store.searchMessage != nil { results } else { shelf }
            }
            .padding(.horizontal, 12).padding(.top, 14)
        }
        .onChange(of: query) { if query.isEmpty { store.clearSearch() } }
    }

    private var prompt: String {
        switch mode {
        case .title: "民法、個人情報保護法…"
        case .words: "条文に出てくることば"
        case .cases: "解雇権 濫用"
        }
    }

    private var results: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if let m = store.searchMessage { small(m) }
                if let hits = store.lawHits {
                    small(hits.isEmpty ? "見つかりませんでした。" : hits.count == 100 ? "はじめの100件" : "\(hits.count)件")
                    ForEach(hits) { l in entry(l.title, l.number, on: l.id == store.law?.info.id) { store.open(id: l.id) } }
                }
                if let hits = store.wordHits {
                    small(hits.isEmpty ? "見つかりませんでした。" : "\(store.wordTotal)の法令に出てきます")
                    ForEach(hits) { h in
                        entry(h.law.title, h.snippets.joined(separator: "\n"), on: h.law.id == store.law?.info.id) { store.open(h) }
                    }
                }
            }
            .padding(.bottom, 12)
        }
        .scrollIndicators(.never)
    }

    private var shelf: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("", selection: $tab) { ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                .pickerStyle(.segmented).labelsHidden()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    switch tab {
                    case .shelf:
                        if !store.recents.isEmpty {
                            small("さいきん")
                            ForEach(store.recents.prefix(5)) { l in entry(l.title, "", on: l.id == store.law?.info.id) { store.open(id: l.id) } }
                        }
                        ForEach(Shelf.groups, id: \.self) { g in
                            small(g).padding(.top, 6)
                            Flow(spacing: 5) {
                                ForEach(Shelf.laws.filter { $0.group == g }, id: \.id) { l in
                                    Chip(text: l.short, on: l.id == store.law?.info.id) { store.open(id: l.id) }.help(l.title)
                                }
                            }
                        }
                    case .contents:
                        let heads = (store.law?.blocks ?? []).filter { !$0.suppl && $0.kind != .article && $0.kind != .loose }
                        if heads.isEmpty { small("この法令には章や節がありません。") }
                        ForEach(heads) { b in
                            entry(b.title, "", on: false, indent: level(b)) { store.closePDF(); store.scroll(to: b.id) }
                        }
                    case .marks:
                        if store.bookmarks.isEmpty { small("条文や判例の、しおりのマークを押すとここに並びます。") }
                        ForEach(store.bookmarks) { m in
                            entry(m.precedent?.name ?? "\(m.law?.title ?? "")　\(Numerals.courtStyle(m.num ?? ""))",
                                  m.precedent.map { "\($0.court)　\($0.date)" } ?? m.caption ?? "", on: false) { store.open(m) }
                                .contextMenu { Button("しおりを外す") { store.toggle(m) } }
                        }
                    }
                }
                .padding(.bottom, 12)
            }
            .scrollIndicators(.never)
        }
    }

    private func level(_ b: LawBlock) -> Int { if case .heading(let n) = b.kind { n } else { 0 } }

    private func small(_ s: String) -> some View {
        Text(s).font(.mincho(11).weight(.semibold)).foregroundStyle(p.icon).padding(.vertical, 3)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func entry(_ title: String, _ sub: String, on: Bool, indent: Int = 0, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.mincho(13)).foregroundStyle(p.ink).lineLimit(3)
                if !sub.isEmpty { Text(sub).font(.mincho(10.5)).foregroundStyle(p.icon).lineLimit(4) }
            }
            .multilineTextAlignment(.leading)
            .padding(.leading, CGFloat(indent) * 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 7).padding(.vertical, 5)
            .background(on ? p.selectedFill : .clear, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false)
    }
}

// MARK: - 部品

struct Chip: View {
    let text: String
    let on: Bool
    let action: () -> Void
    @Environment(\.night) private var night

    var body: some View {
        let p = Palette(night: night)
        Button(action: action) {
            Text(text).font(.mincho(12).weight(on ? .bold : .regular)).foregroundStyle(p.ink).lineLimit(1)
                .padding(.horizontal, 9).frame(height: 23)
                .background(on ? p.selectedFill : .clear, in: Capsule())
                .overlay(Capsule().stroke(on ? p.icon : p.divider))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain).focusable(false)
    }
}

/// 左から並べて、入りきらなければ次の行へ
struct Flow: Layout {
    var spacing: CGFloat

    private func place(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, points: [CGPoint] = []
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += row + spacing; row = 0 }
            points.append(CGPoint(x: x, y: y))
            x += s.width + spacing
            row = max(row, s.height)
        }
        return (points, CGSize(width: width, height: y + row))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        place(proposal.width ?? 200, subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, q) in zip(subviews, place(bounds.width, subviews).points) {
            v.place(at: CGPoint(x: bounds.minX + q.x, y: bounds.minY + q.y), proposal: .unspecified)
        }
    }
}

struct RoundButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @Environment(\.night) private var night

    var body: some View {
        let p = Palette(night: night)
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(p.icon)
                .frame(width: 28, height: 28).contentShape(Circle())
        }
        .buttonStyle(.plain).focusable(false).help(help).accessibilityLabel(help)
        .padding(4)
        .background(p.panel, in: Circle())
        .overlay(Circle().stroke(p.panelStroke))
    }
}

/// 窓の見た目を整える
struct WindowSetup: NSViewRepresentable {
    func makeNSView(context: Context) -> Hook { Hook() }
    func updateNSView(_ view: Hook, context: Context) {}

    final class Hook: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.titlebarAppearsTransparent = true
            window?.isMovableByWindowBackground = true
            window?.collectionBehavior.insert(.fullScreenPrimary)
        }
    }
}
