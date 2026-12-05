//
//  ShirabeApp.swift
//  Shirabe（調べ）
//
//  Copyright (C) 2026  synchrium
//
//  「どれを消していいか」を 1 つずつ説明する掃除アプリ。消すときはゴミ箱に入れるだけ（履歴から元に戻せる）
//

import AppKit
import Observation
import SwiftUI

@main
struct ShirabeApp: App {
    @State private var model = Model()
    @State private var chat = Chat()
    @State private var chatOn = false
    @AppStorage(Pref.scale) private var scale = TextSize.standard.rawValue

    init() {
        // 前に選んだ外観を、窓を出す前に
        let t = Theme(rawValue: UserDefaults.standard.string(forKey: Pref.theme) ?? "") ?? .auto
        DispatchQueue.main.async { t.apply() }
    }

    var body: some Scene {
        WindowGroup("Shirabe") {
            ContentView(model: model, chat: chat, chatOn: $chatOn)
                .frame(minWidth: 980, minHeight: 620)
                .task { model.scan(); if Demo.on { await Demo.shoot(model) } }
        }
        .defaultSize(width: 1240, height: 820)
        .commands {
            CommandGroup(after: .toolbar) {
                Button(L("調べなおす")) { model.scan() }.keyboardShortcut("r")
                Divider()
                Button(L("文字を大きく")) { scale = TextSize.step(scale, 1) }.keyboardShortcut("+")
                Button(L("文字を小さく")) { scale = TextSize.step(scale, -1) }.keyboardShortcut("-")
                Button(L("文字の大きさを標準に")) { scale = TextSize.standard.rawValue }.keyboardShortcut("0")
                Divider()
                Button(L("AI に相談（会話のパネル）")) { chatOn.toggle() }
                    .keyboardShortcut("j", modifiers: [.command, .option])
            }
        }
        Settings { SettingsView() }
        Window(L("履歴"), id: "history") { HistoryView() }
            .keyboardShortcut("y")
            .defaultSize(width: 980, height: 620)
    }
}

/// 左の一覧で選ぶもの
enum Place: Hashable {
    case all
    case cat(Category)
}

@Observable
final class Model {
    var items: [Item] = []
    var checked: Set<String> = []
    var scanning = false
    var progress = ""
    /// 左で選んでいるもの（List の選ぶ値は Optional になるので、「すべて」も値として持つ）
    var place: Place? = .all { didSet { fixSelection() } }
    var category: Category? { if case let .cat(c) = place { c } else { nil } }
    var selected: Item.ID?
    var scannedAt: Date?
    /// 自分で付けたチェック・外したチェック（おすすめとちがうものだけ）。調べなおしても、閉じても覚えておく
    var userOn: Set<String> = Demo.on ? [] : Set(UserDefaults.standard.stringArray(forKey: "checkOn") ?? []) {
        didSet { if !Demo.on { UserDefaults.standard.set(Array(userOn), forKey: "checkOn") } }
    }
    var userOff: Set<String> = Demo.on ? [] : Set(UserDefaults.standard.stringArray(forKey: "checkOff") ?? []) {
        didSet { if !Demo.on { UserDefaults.standard.set(Array(userOff), forKey: "checkOff") } }
    }
    /// 今の一覧で、自分で変えたチェックの数（おすすめに戻すボタンを押せるか）
    var customCount: Int { items.filter { userOn.contains($0.id) || userOff.contains($0.id) }.count }

    /// おすすめ（消してよい）に、自分で付けた・外した分を重ねる
    func applyChecks() {
        checked = Set(items.filter { $0.verdict != .keep && ($0.checkedAtFirst || userOn.contains($0.id)) && !userOff.contains($0.id) }.map(\.id))
    }
    /// おすすめのチェックに戻す（自分で変えた分を忘れる）
    func recommend() { userOn = []; userOff = []; applyChecks() }
    /// チェックを全部外す（おすすめの分も「外した」として覚える）
    func clearChecks() { userOn = []; userOff = Set(items.filter(\.checkedAtFirst).map(\.id)); checked = [] }

    /// この Mac の空き（Finder と同じ「使える容量」）と全体
    var disk: (free: Int64, total: Int64)?

    /// 右の欄に出すのは、今の一覧にあるものだけ（場所を変えたら、その場所の 1 つ目を選ぶ）
    func fixSelection() {
        if let s = selected, shown.contains(where: { $0.id == s }) { return }
        selected = shown.first?.id
    }

    /// 空きの大きさを読み直す（調べたとき・ゴミ箱に入れたとき）
    func refreshDisk() {
        if Demo.on { disk = (Demo.free, Demo.total); return }
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: keys),
              let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity else { disk = nil; return }
        disk = (free, Int64(total))
    }

    var shown: [Item] { category.map { c in items.filter { $0.category == c } } ?? items }
    var checkedItems: [Item] { items.filter { checked.contains($0.id) } }
    var checkedSize: Int64 { checkedItems.reduce(0) { $0 + $1.size } }

    func items(in c: Category?) -> [Item] { c.map { c in items.filter { $0.category == c } } ?? items }
    func size(_ list: [Item]) -> Int64 { list.reduce(0) { $0 + $1.size } }

    func scan() {
        guard !scanning else { return }
        scanning = true
        progress = ""
        refreshDisk()
        // 見本モード（README のスクショ用）：この Mac を調べず、見本の項目を並べる
        if Demo.on {
            Demo.onRestore = { [weak self] in self?.scan() }
            items = Demo.items()
            applyChecks()
            scanning = false
            scannedAt = Date()
            fixSelection()
            return
        }
        let running = runningNames()
        Task.detached(priority: .userInitiated) {
            var s = Scanner(running: running)
            s.onProgress = { name in Task { @MainActor in self.progress = name } }
            let found = s.scan()
            await MainActor.run {
                self.items = found
                // 初めからチェックするのは「消してよい」だけ。自分で付けた・外したチェックは覚えているとおりに
                self.applyChecks()
                self.scanning = false
                self.scannedAt = Date()
                self.fixSelection()
                self.refreshDisk()
            }
        }
    }

    // MARK: ゴミ箱に入れる

    /// 確かめの窓を出しているか
    var confirming = false
    /// 終わったあとの結果（出しているあいだ）
    var result: TrashResult?

    /// 実際にゴミ箱に入れるもの（消さない・ゴミ箱そのもの・見る許可の無いものは入れない）
    /// 実際にゴミ箱に入れるもの：左で場所を選んでいればその場所のチェックだけ（「すべて」なら全部）
    var toTrash: [Item] {
        checkedItems.filter { $0.verdict != .keep && $0.category != .trash && !$0.needsAccess && (category == nil || $0.category == category) }
    }

    /// チェックしたものをゴミ箱へ。直前に、持ち主のアプリが動き出していないか確かめる
    func trash() {
        if Demo.on { demoTrash(); return }   // 見本モードでは何もゴミ箱に入れない（見せかけだけ）
        let list = toTrash
        let runningNow = runningNames()
        var r = TrashResult()
        var log: [LogEntry] = []
        for it in list {
            if it.category == .caches, inUse(it.folderName, runningNow) {
                let why = L("いま {0} が動いているので飛ばしました", it.name)
                r.skipped.append((it, why))
                log.append(LogEntry(date: Date(), action: .skipped, name: it.name, category: it.category.rawValue, size: it.size,
                                    paths: it.allPaths, note: why))
                continue
            }
            // ゴミ箱の中のどこに入ったかも覚えておく（履歴の「元に戻す」で使う）
            var moved: [String] = []
            do {
                for p in it.allPaths {
                    guard FileManager.default.fileExists(atPath: p) else { moved.append(""); continue }
                    var out: NSURL?
                    try FileManager.default.trashItem(at: URL(fileURLWithPath: p), resultingItemURL: &out)
                    moved.append(out?.path ?? "")
                }
                r.done.append(it)
                log.append(LogEntry(date: Date(), action: .trashed, name: it.name, category: it.category.rawValue, size: it.size,
                                    paths: it.allPaths, trashed: moved))
            } catch {
                r.failed.append((it, error.localizedDescription))
                log.append(LogEntry(date: Date(), action: .failed, name: it.name, category: it.category.rawValue, size: it.size,
                                    paths: it.allPaths, trashed: moved, note: error.localizedDescription))
            }
        }
        HistoryStore.shared.add(log)
        confirming = false
        result = r
        refreshDisk()
        checked.subtract(r.done.map(\.id))
        scan()
    }

    /// 見本モードの「ゴミ箱に入れる」：本物には触らず、一覧から外して空きを増やし、履歴にも載せる
    private func demoTrash() {
        var r = TrashResult()
        let log = toTrash.map { it in
            r.done.append(it)
            return LogEntry(date: Date(), action: .trashed, name: it.name, category: it.category.rawValue, size: it.size,
                            paths: it.allPaths, trashed: Demo.trash(it))
        }
        HistoryStore.shared.add(log)
        confirming = false
        result = r
        checked.subtract(r.done.map(\.id))
        scan()
    }

    // MARK: もっと調べる

    /// 「コピーしました」を出している項目
    var copiedID: Item.ID?

    /// AI にそのまま貼れる質問文（ユーザー名が出ないよう、場所は ~ で書く）
    func question(_ it: Item) -> String {
        let place = it.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")
        var lines = [
            L("Mac の「{0}」（{1}）は消しても大丈夫ですか？ 何のためのものか、消すとどうなるか、消すならどうするのが安全かを、初心者にも分かるように教えてください。", place, sizeText(it.size)),
            "",
            L("Mac のアプリ「Shirabe」で調べたこと："),
            L("・名前：{0}", it.name),
            L("・Shirabe の判定：{0}", it.verdict.label),
            L("・これは何か：{0}", it.what),
            L("・{0}：{1}", it.verdict == .safe ? L("消すとどうなるか") : L("注意"), it.effect),
        ]
        lines += it.clues.map { L("・{0}", $0.text.replacingOccurrences(of: NSHomeDirectory(), with: "~")) }
        if !it.top.isEmpty { lines.append(L("・中の大きいもの：") + it.top.prefix(5).map { L("{0}（{1}）", $0.name, sizeText($0.size)) }.joined(separator: L("、"))) }
        return lines.joined(separator: "\n")
    }

    func copyQuestion(_ it: Item) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(question(it), forType: .string)
        copiedID = it.id
    }

    /// フォルダーの名前で検索（押したときだけブラウザーが開く。送るのは名前だけ）
    func searchWeb(_ it: Item) {
        let q = L("{0} mac 消していい", it.folderName)
        var c = URLComponents(string: "https://www.google.com/search")!
        c.queryItems = [URLQueryItem(name: "q", value: q)]
        if let u = c.url { NSWorkspace.shared.open(u) }
    }

    func toggle(_ it: Item) {
        guard it.verdict != .keep else { return }
        if checked.contains(it.id) {
            checked.remove(it.id)
            if it.checkedAtFirst { userOff.insert(it.id) } else { userOn.remove(it.id) }
        } else {
            checked.insert(it.id)
            if it.checkedAtFirst { userOff.remove(it.id) } else { userOn.insert(it.id) }
        }
    }
}

// MARK: - 画面

struct ContentView: View {
    @Bindable var model: Model
    var chat: Chat
    @Binding var chatOn: Bool
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Pref.scale) private var scale = TextSize.standard.rawValue

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
            List(selection: $model.place) {
                sideRow(nil, L("すべて"), "square.grid.2x2")
                    .tag(Place.all)
                Section {
                    ForEach(Category.allCases) { c in
                        sideRow(c, c.title, c.symbol).tag(Place.cat(c))
                    }
                } header: {
                    Text(L("場所")).sfont(.caption, bold: true)
                }
            }
            .listStyle(.sidebar)
            diskGauge
            }
            .frame(width: 260 * scale)
            Divider()
            VStack(spacing: 0) {
                header
                Divider()
                if model.scanning && model.items.isEmpty {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text(L("調べています… {0}", model.progress)).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    HStack(spacing: 0) {
                        list.frame(maxWidth: .infinity, maxHeight: .infinity)
                        Divider()
                        detail.frame(width: 380 * scale).frame(maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if chatOn {
                    Divider()
                    ChatPanel(chat: chat, item: chatItem) { chatOn = false }
                }
                Divider()
                footer
            }
        }
        .sfont(.body)
        .navigationTitle("Shirabe")
        .sheet(isPresented: $model.confirming) { ConfirmSheet(model: model) }
        .sheet(item: $model.result) { r in ResultSheet(result: r) { model.result = nil } }
    }

    /// 会話のパネルに渡す、今選んでいる項目
    var chatItem: (id: String, name: String, detail: String, paths: [String])? {
        guard let id = model.selected, let it = model.items.first(where: { $0.id == id }) else { return nil }
        return (it.id, it.name, model.question(it), it.allPaths)
    }

    /// 左の下：この Mac の空き
    @ViewBuilder var diskGauge: some View {
        if let d = model.disk, d.total > 0 {
            let used = Double(d.total - d.free) / Double(d.total)
            VStack(alignment: .leading, spacing: 5) {
                Label(L("この Mac の空き"), systemImage: "internaldrive").sfont(.caption, bold: true).foregroundStyle(.secondary)
                Text(L("{0}（全体 {1}）", sizeText(d.free), sizeText(d.total))).sfont(.callout, bold: true).monospacedDigit()
                ProgressView(value: used)
                    .tint(used > 0.9 ? .red : used > 0.8 ? .orange : .accentColor)
                Text(L("ゴミ箱に入れたものは、ゴミ箱を空にすると空きになります"))
                    .sfont(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .help(L("Finder の「情報を見る」と同じ、使える空き（消してもよい一時的なものを含む）"))
        }
    }

    func sideRow(_ c: Category?, _ title: String, _ symbol: String) -> some View {
        let list = model.items(in: c)
        let on = list.filter { model.checked.contains($0.id) }
        return HStack {
            Label(title, systemImage: symbol).sfont(.body)
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                // 調べている間（まだ何も無いとき）は「—」。0 KB だと、何も無いように見えるので
                Text(model.scanning && model.items.isEmpty ? "—" : sizeText(model.size(list))).sfont(.caption).monospacedDigit()
                if !on.isEmpty {
                    Text("✓ \(sizeText(model.size(on)))").sfont(.caption2).foregroundStyle(.green).monospacedDigit()
                }
            }
        }
        .padding(.vertical, 2)
    }

    var header: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.category?.title ?? L("すべて")).sfont(.title2, bold: true)
                Text(model.category?.about
                     ?? L("消してもよさそうなものを、1 つずつ「何か」「消すとどうなるか」と一緒に並べます。初めからチェックするのは「消してよい」ものだけです。"))
                    .sfont(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Button { model.scan() } label: {
                    Label(model.scanning ? L("調べています…") : L("調べなおす"), systemImage: "arrow.clockwise").sfont(.body)
                }
                .controlSize(scale >= 1.3 ? .large : .regular)
                .disabled(model.scanning)
                HStack(spacing: 6) {
                    Button { chatOn.toggle() } label: { Label(L("AI に相談"), systemImage: "bubble.left.and.text.bubble.right").sfont(.body) }
                        .tint(chatOn ? .accentColor : nil)
                        .buttonStyle(.bordered)
                        .help(L("この Mac の Claude Code に、選んでいる項目について相談する（⌥⌘J）"))
                    Button { openWindow(id: "history") } label: { Label(L("履歴"), systemImage: "clock.arrow.circlepath").sfont(.body) }
                        .help(L("ゴミ箱に入れたものの履歴と、元に戻す（⌘Y）"))
                }
                if let at = model.scannedAt {
                    Text(L("調べた日時 {0}", at.fmt(date: .omitted, time: .shortened))).sfont(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(20)
        .fixedSize(horizontal: false, vertical: true)
    }

    var list: some View {
        List(selection: $model.selected) {
            ForEach(model.shown) { it in
                Row(item: it, checked: model.checked.contains(it.id), showCategory: model.category == nil) { model.toggle(it) }
                    .tag(it.id)
            }
        }
        .listStyle(.inset)
    }

    @ViewBuilder var detail: some View {
        if let id = model.selected, let it = model.items.first(where: { $0.id == id }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        ItemIcon(item: it, size: 44 * scale)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(it.name).sfont(.title3, bold: true).lineLimit(2)
                            VerdictBadge(verdict: it.verdict)
                        }
                    }
                    Text(sizeText(it.size)).sfont(.big, bold: true).monospacedDigit()
                    box(L("これは何？"), it.what, "questionmark.circle")
                    box(it.verdict == .safe ? L("消すとどうなる？") : it.verdict == .keep ? L("消さない理由") : L("迷う理由"), it.effect,
                        it.verdict == .safe ? "checkmark.circle" : it.verdict == .keep ? "lock" : "exclamationmark.circle")
                    if it.needsAccess {
                        Button {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                        } label: { Label(L("システム設定を開く"), systemImage: "gearshape").sfont(.body) }
                        .buttonStyle(.borderedProminent)
                    }
                    if !it.clues.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Label(L("調べた手がかり"), systemImage: "magnifyingglass").sfont(.caption, bold: true).foregroundStyle(.secondary)
                            ForEach(it.clues, id: \.self) { c in
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Image(systemName: c.symbol)
                                        .foregroundStyle(c.kind == .good ? Color.green : c.kind == .warn ? Color.orange : Color.secondary)
                                    Text(c.text).sfont(.callout).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                    }
                    if it.top.count > 1 || !it.leftoverTop.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(it.category == .leftovers && it.leftoverTop.count > 0 ? L("残っている場所") : L("中の大きいもの"), systemImage: "chart.bar").sfont(.caption, bold: true).foregroundStyle(.secondary)
                            ForEach(it.top, id: \.self) { t in
                                HStack {
                                    Text(t.name).sfont(.callout).lineLimit(1).truncationMode(.middle)
                                    Spacer()
                                    Text(sizeText(t.size)).sfont(.callout).monospacedDigit().foregroundStyle(.secondary)
                                }
                                GeometryReader { g in
                                    Capsule().fill(Color.accentColor.opacity(0.5))
                                        .frame(width: max(2, g.size.width * CGFloat(t.size) / CGFloat(max(it.top[0].size, 1))))
                                }
                                .frame(height: 4)
                            }
                        }
                    }
                    // 消すかどうかより、まず知ること：AI や検索で調べるきっかけ
                    VStack(alignment: .leading, spacing: 6) {
                        Label(L("もっと調べる"), systemImage: "sparkle.magnifyingglass").sfont(.caption, bold: true).foregroundStyle(.secondary)
                        HStack {
                            Button { model.copyQuestion(it) } label: { Label(L("AI に聞く文をコピー"), systemImage: "doc.on.doc").sfont(.body) }
                            Button { model.searchWeb(it) } label: { Label(L("Web で調べる"), systemImage: "safari").sfont(.body) }
                            Button { chatOn = true } label: { Label(L("AI に相談"), systemImage: "bubble.left.and.text.bubble.right").sfont(.body) }
                                .help(L("この Mac の Claude Code に、この項目について相談する（⌥⌘J）"))
                        }
                        if model.copiedID == it.id {
                            Text(L("コピーしました。ChatGPT や Claude などに貼り付けて聞いてみてください")).sfont(.caption).foregroundStyle(.green)
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("場所")).sfont(.caption, bold: true).foregroundStyle(.secondary)
                        Text(it.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                            .sfont(.callout, mono: true).textSelection(.enabled)
                        Button { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: it.path)]) } label: { Text(L("Finder で見る")).sfont(.body) }
                    }
                    if let d = it.modified {
                        Text(L("最後に変わった日：{0}", d.fmt(date: .abbreviated, time: .omitted))).sfont(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            Text(L("左の一覧から選ぶと、ここに説明が出ます")).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    func box(_ title: String, _ text: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol).sfont(.caption, bold: true).foregroundStyle(.secondary)
            Text(text).sfont(.body).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }

    /// 下の帯：チェックしたものを、場所ごとにいつも全部見せる（見えていない所のチェックを作らない）
    var footer: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                if let c = model.category {
                    // 場所を選んでいるとき：ゴミ箱に入れるのは、この場所のチェックだけ
                    let here = model.toTrash
                    Text(L("{0}でチェックしたもの {1} 件・{2}", c.title, here.count, sizeText(model.size(here)))).sfont(.headline)
                    let others = model.checkedItems.count - model.checkedItems.filter { $0.category == c }.count
                    Text(others > 0 ? L("ゴミ箱に入れるのは、この場所の分だけです（ほかの場所のチェック {0} 件は「すべて」から）", others) : L("ゴミ箱に入れるのは、この場所の分だけです"))
                        .sfont(.caption).foregroundStyle(.secondary)
                } else {
                    Text(L("チェックしたもの {0} 件・{1}", model.checkedItems.count, sizeText(model.checkedSize))).sfont(.headline)
                    HStack(spacing: 6) {
                        ForEach(Category.allCases) { c in
                            let on = model.checkedItems.filter { $0.category == c }
                            if !on.isEmpty {
                                Text("\(c.title) \(on.count)").sfont(.caption)
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(.green.opacity(0.15), in: Capsule())
                            }
                        }
                    }
                }
            }
            Spacer()
            Menu {
                Button(L("チェックを全部外す")) { model.clearChecks() }
                Button(L("おすすめのチェックに戻す")) { model.recommend() }
            } label: { Text(L("チェック")).sfont(.body) }
            .fixedSize()
            VStack(alignment: .trailing, spacing: 4) {
                Button { model.recommend() } label: { Label(L("おすすめに戻す"), systemImage: "sparkles").sfont(.body) }
                    .controlSize(scale >= 1.3 ? .large : .regular)
                    .disabled(model.customCount == 0 || model.scanning)
                    .help(L("「消してよい」だけにチェックした、初めの状態に戻します"))
                Text(model.customCount > 0 ? L("自分で変えたチェック {0} 件", model.customCount) : L("おすすめのとおりです"))
                    .sfont(.caption).foregroundStyle(.secondary)
            }
            VStack(alignment: .trailing, spacing: 4) {
                Button { model.confirming = true } label: { Text(L("ゴミ箱に入れる…")).sfont(.body) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(scale >= 1.3 ? .large : .regular)
                    .disabled(model.toTrash.isEmpty || model.scanning)
                Text(L("ゴミ箱に入れるので、あとから戻せます")).sfont(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }
}

struct Row: View {
    @AppStorage(Pref.scale) private var scale = TextSize.standard.rawValue
    let item: Item
    let checked: Bool
    let showCategory: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: toggle) {
                Image(systemName: item.verdict == .keep ? "lock.fill" : checked ? "checkmark.square.fill" : "square")
                    .sfont(.title3)
                    .foregroundStyle(item.verdict == .keep ? Color.secondary : checked ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .disabled(item.verdict == .keep)
            .help(item.verdict == .keep ? L("消さないものはチェックできません") : "")
            ItemIcon(item: item, size: 28 * scale)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).sfont(.body).lineLimit(1)
                Text(showCategory ? "\(item.category.title) · \(item.what)" : item.what)
                    .sfont(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VerdictBadge(verdict: item.verdict)
            Text(sizeText(item.size)).sfont(.body).monospacedDigit().frame(width: 80 * scale, alignment: .trailing)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

struct VerdictBadge: View {
    let verdict: Verdict

    var body: some View {
        let c: Color = verdict == .safe ? .green : verdict == .think ? .orange : .secondary
        Text(verdict.label).sfont(.caption, bold: true)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .foregroundStyle(c)
            .background(c.opacity(0.15), in: Capsule())
    }
}

struct ItemIcon: View {
    let item: Item
    let size: CGFloat

    var body: some View {
        if let app = item.appPath {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app)).resizable().frame(width: size, height: size)
        } else {
            Image(systemName: item.category.symbol).font(.system(size: size * 0.55))
                .frame(width: size, height: size).foregroundStyle(.secondary)
        }
    }
}

// MARK: - ゴミ箱に入れる：確かめと結果

struct TrashResult: Identifiable {
    let id = UUID()
    var done: [Item] = []
    var skipped: [(Item, String)] = []
    var failed: [(Item, String)] = []
    var size: Int64 { done.reduce(0) { $0 + $1.size } }
}

struct ConfirmSheet: View {
    let model: Model
    /// 開いたときの一覧（入れたあと閉じていく間に「0 件・0 KB」へ変わって見えないように、開いたときのまま出す）
    @State private var list: [Item]

    init(model: Model) {
        self.model = model
        _list = State(initialValue: model.toTrash)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("{0}{1} 件・{2} をゴミ箱に入れます", model.category.map { $0.title + L("の ") } ?? "", list.count, sizeText(model.size(list)))).sfont(.title2, bold: true)
            Text(L("ゴミ箱に入れるだけなので、空にするまでは Finder の「戻す」で元に戻せます。キャッシュは、次にアプリを使うときに作り直されます。"))
                .sfont(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            List(list) { it in
                HStack {
                    ItemIcon(item: it, size: 20)
                    Text(it.name).sfont(.body).lineLimit(1)
                    Spacer()
                    VerdictBadge(verdict: it.verdict)
                    Text(sizeText(it.size)).sfont(.body).monospacedDigit()
                }
            }
            .frame(minHeight: 180, maxHeight: 320)
            if list.contains(where: { $0.verdict == .think }) {
                Label(L("「迷う」のものも入っています。あなたが選んだものです。"), systemImage: "exclamationmark.triangle")
                    .sfont(.callout).foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button { model.confirming = false } label: { Text(L("やめる")).sfont(.body) }
                    .keyboardShortcut(.cancelAction)
                Button { model.trash() } label: { Text(L("ゴミ箱に入れる")).sfont(.body) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 560)
    }
}

/// 何をしたかを、うまくいったときもちゃんと言う
struct ResultSheet: View {
    let result: TrashResult
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(result.failed.isEmpty ? L("片付きました") : L("終わりました（できなかったものがあります）"),
                  systemImage: result.failed.isEmpty ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .sfont(.title2, bold: true)
                .foregroundStyle(result.failed.isEmpty ? .green : .orange)
            Text(L("{0} 件・{1} をゴミ箱に入れました。空にするまでは、Finder の「戻す」で元に戻せます。", result.done.count, sizeText(result.size)))
                .sfont(.body).fixedSize(horizontal: false, vertical: true)
            List {
                ForEach(result.done) { it in line(L("ゴミ箱へ"), it.name, sizeText(it.size), .green) }
                ForEach(result.skipped, id: \.0.id) { it, why in line(L("飛ばした"), it.name, why, .orange) }
                ForEach(result.failed, id: \.0.id) { it, why in line(L("できなかった"), it.name, why, .red) }
            }
            .frame(minHeight: 160, maxHeight: 320)
            HStack {
                Button { NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/.Trash")) } label: { Text(L("ゴミ箱を開く")).sfont(.body) }
                Spacer()
                Button(action: close) { Text(L("閉じる")).sfont(.body) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 560)
    }

    func line(_ what: String, _ name: String, _ note: String, _ c: Color) -> some View {
        HStack {
            Text(what).sfont(.caption, bold: true).foregroundStyle(c).frame(width: 80, alignment: .leading)
            Text(name).sfont(.body).lineLimit(1)
            Spacer()
            Text(note).sfont(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}
