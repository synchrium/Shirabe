//
//  Scanner.swift
//  Shirabe（調べ）
//
//  Copyright (C) 2026  synchrium
//
//  Mac の中の「消してもよさそうなもの」を調べて、1 つずつ「何か・消すとどうなるか・消してよいか」を決める。
//  調べるだけで、ファイルは何も変えない（ゴミ箱に入れるのは ShirabeApp.swift の trash()）
//

import AppKit
import Foundation

/// 消してよいかの判定
nonisolated enum Verdict: Int, Comparable {
    /// 消してよい（初めからチェック）
    case safe
    /// 迷う（初めはチェックしない。理由を書く）
    case think
    /// 消さない（チェックできない）
    case keep

    static func < (a: Verdict, b: Verdict) -> Bool { a.rawValue < b.rawValue }

    var label: String {
        switch self {
        case .safe: L("消してよい")
        case .think: L("迷う")
        case .keep: L("消さない")
        }
    }
}

/// 調べる場所の種類
nonisolated enum Category: String, CaseIterable, Identifiable {
    case caches = "アプリのキャッシュ"
    case logs = "記録（ログ）"
    case xcode = "Xcode の作業場所"
    case developer = "開発の道具"
    case leftovers = "消したアプリの残り"
    case forgotten = "大きくて忘れがちなもの"
    case system = "ドライバー・常駐する部品"
    case downloads = "ダウンロードの大きいもの"
    case trash = "ゴミ箱"

    var id: String { rawValue }
    /// 画面に出す名前（いまの言語で）
    var title: String { L(rawValue) }

    var symbol: String {
        switch self {
        case .caches: "shippingbox"
        case .logs: "doc.text"
        case .xcode: "swift"
        case .developer: "hammer"
        case .leftovers: "puzzlepiece.extension"
        case .forgotten: "externaldrive"
        case .system: "gearshape.2"
        case .downloads: "arrow.down.circle"
        case .trash: "trash"
        }
    }

    var about: String {
        switch self {
        case .caches: L("アプリが速く動くためにためておく一時データ。ほとんどは消しても、次に使うときに作り直されます。")
        case .logs: L("アプリや Mac が書いた記録。困ったときの調べ物に使うことがありますが、ふだんは要りません。")
        case .xcode: L("Xcode がビルドのたびに作る作業場所（DerivedData）など。標準の場所のほかに、プロジェクトのフォルダーの中に作られていることもあり、知らないうちに何 GB にもなります。")
        case .developer: L("npm・Gradle・コマンドの道具（~/.cache）などが作る入れ物。作り直せるものと、取っておきたいものが混ざっています。")
        case .leftovers: L("アプリ本体は消したのに、設定や保存場所が残っているもの。試しに入れて消したつもりのアプリや、どこにあるか分からなかったものも、ここで分かります。ログインのたびに動こうとしている、持ち主のいない設定も見つけます。")
        case .system: L("ドライバーや、Mac の起動・ログインのときに動く部品、ウイルス対策・VPN の拡張など、アプリが Mac の奥に入れたもの。いま何がずっと動いているかが分かります。管理者のパスワードが要る場所なので、Shirabe では消しません（持ち主のアプリと削除アプリを案内します）。")
        case .forgotten: L("仮想マシン・iPhone のバックアップ・macOS のインストーラーなど、1 つで何 GB にもなるのに、あることを忘れがちなもの。「消してよい」とは言い切れないので、初めはチェックしません。まずは、何があるかを知るところから。")
        case .downloads: L("ダウンロードフォルダーの 100 MB 以上のもの。要るかどうかはあなたにしか分からないので、初めはチェックしません。")
        case .trash: L("ゴミ箱の中身。空にすると戻せないので、初めはチェックしません。")
        }
    }
}

nonisolated struct TopEntry: Hashable { let name: String; let size: Int64 }

nonisolated struct Item: Identifiable, Hashable {
    var id: String { path }
    let category: Category
    /// 画面に出す名前（アプリの名前が分かればそれ）
    let name: String
    let path: String
    let size: Int64
    let verdict: Verdict
    /// これは何か
    let what: String
    /// 消すとどうなるか（消さない・迷う理由もここ）
    let effect: String
    /// 持ち主のアプリ（分かれば）
    let appPath: String?
    let modified: Date?
    /// 持ち主の手がかり（~/.cache の道具など）
    var ownerClue: String? = nil
    /// 調べた手がかり
    var clues: [Clue] = []
    /// 中の大きいもの（すぐ下の名前と大きさ、大きい順）
    var top: [TopEntry] = []
    /// 見る許可が無い（フルディスクアクセスが要る）
    var needsAccess = false
    /// 中身から作る手がかりのほかに足すもの（ドライバーやインストーラーの記録など）
    var extraClues: [Clue] = []
    /// ほかにもある場所（消したアプリの残りは、何か所にも散らばっている）
    var extraPaths: [String] = []
    /// 消したアプリの残りの、場所ごとの大きさ
    var leftoverTop: [TopEntry] = []

    var allPaths: [String] { [path] + extraPaths }

    /// 初めからチェックするか：「消してよい」だけ。ただし消したアプリの残りは、眺めて選んでもらう（Shirabe は調べて見せる道具）
    var checkedAtFirst: Bool { verdict == .safe && category != .leftovers }

    var folderName: String { (path as NSString).lastPathComponent }
}

/// 調べる。重いので裏で呼ぶ
nonisolated struct Scanner {
    let home = NSHomeDirectory()
    let running: Set<String>
    let memo = InspectionMemo()
    /// 調べた中身の数を知らせる
    var onProgress: (@Sendable (String) -> Void)?

    init(running: Set<String>) { self.running = running }

    func scan() -> [Item] {
        var out: [Item] = []
        out += caches()
        out += logs()
        out += developer()
        out += scatteredDerivedData()
        out += dotCache()
        out += leftovers()
        out += forgotten()
        out += systemParts()
        out += downloads()
        out += trash()
        out = out.map { it in
            guard let ins = memo[it.path] else { return it }
            var it = it
            it.clues = clues(for: it, ins, owner: it.ownerClue) + it.extraClues
            it.top = !it.leftoverTop.isEmpty ? it.leftoverTop
                : ins.top.sorted { $0.value > $1.value }.prefix(6).map { TopEntry(name: $0.key, size: $0.value) }
            return it
        }
        // 小さくても、よく聞かれる ~/.cache の道具（claude など）は出す
        return out.filter { $0.size >= 1_000_000 || $0.needsAccess || $0.category == .leftovers || $0.category == .system
            || ($0.path.hasPrefix(home + "/.cache/") && Self.dotCacheKnown[$0.folderName] != nil) }.sorted { $0.size > $1.size }
    }

    // MARK: - 場所ごと

    func caches() -> [Item] {
        let dir = home + "/Library/Caches"
        return children(dir).compactMap { path in
            let name = (path as NSString).lastPathComponent
            onProgress?(name)
            let size = sizeOf(path)
            let r = cacheRule(name)
            return Item(category: .caches, name: r.title, path: path, size: size, verdict: r.verdict,
                        what: r.what, effect: r.effect, appPath: r.app, modified: modified(path))
        }
    }

    func logs() -> [Item] {
        var out: [Item] = []
        for path in children(home + "/Library/Logs") {
            let name = (path as NSString).lastPathComponent
            onProgress?(name)
            let diag = name == "DiagnosticReports"
            out.append(Item(category: .logs, name: diag ? L("クラッシュの報告") : name, path: path, size: sizeOf(path),
                            verdict: .safe,
                            what: diag ? L("アプリが落ちたときの記録（クラッシュレポート）。") : L("「{0}」が書いた記録。", name),
                            effect: diag ? L("消しても困りません。落ちた原因を調べている最中なら、残しておきます。")
                                         : L("消しても困りません。アプリがまた書き始めます。"),
                            appPath: nil, modified: modified(path)))
        }
        return out
    }

    func developer() -> [Item] {
        let xcodeRunning = running.contains("com.apple.dt.Xcode")
        var list: [(String, String, Verdict, String, String)] = [
            ("Library/Developer/Xcode/DerivedData", L("Xcode の作業場所（DerivedData）"),
             xcodeRunning ? .think : .safe,
             L("Xcode がビルドのたびに作る作業場所。"),
             xcodeRunning ? L("Xcode が動いているので、閉じてからにします。消すと次のビルドで作り直します（1 回目は遅くなります）。")
                          : L("消すと次のビルドで作り直します（1 回目は遅くなります）。")),
            ("Library/Developer/Xcode/Archives", L("Xcode のアーカイブ"), .keep,
             L("配ったアプリの元（シンボル付き）。"),
             L("配ったアプリが落ちたときに、原因を調べるのに要ります。消しません。")),
            ("Library/Developer/Xcode/iOS DeviceSupport", L("iPhone ごとの部品（DeviceSupport）"), .safe,
             L("Xcode が、つないだ iPhone・iPad の iOS の版ごとに作る部品。"),
             L("消しても、また iPhone をつないだときに作り直します。古い iOS の分は要りません。")),
            ("Library/Developer/CoreSimulator/Devices", L("シミュレーターの中身"), .think,
             L("iOS シミュレーターに入れたアプリとそのデータ。"),
             L("試しのデータが入っていることがあります。使っていなければ、Xcode の「Devices and Simulators」から消すのが安全です。")),
            ("Library/Developer/CoreSimulator/Caches", L("シミュレーターのキャッシュ"), .safe,
             L("シミュレーターの一時データ。"), L("消しても作り直されます。")),
            (".npm/_cacache", L("npm のキャッシュ"), .safe,
             L("npm がダウンロードした入れ物。"), L("消しても、次に npm install するときに取り直します（npm cache clean と同じ）。")),
            (".gradle/caches", L("Gradle のキャッシュ"), .safe,
             L("Android・Java のビルドの道具がダウンロードした部品。"), L("消しても次のビルドで取り直します。")),
        ]
        list = list.filter { FileManager.default.fileExists(atPath: home + "/" + $0.0) }
        return list.map { rel, title, v, what, effect in
            onProgress?(title)
            let p = home + "/" + rel
            return Item(category: rel.contains("Developer/") ? .xcode : .developer, name: title, path: p, size: sizeOf(p), verdict: v, what: what, effect: effect,
                        appPath: nil, modified: modified(p))
        }
    }

    /// プロジェクトのフォルダーの中に作られた DerivedData（xcodebuild -derivedDataPath や、Xcode の設定で「プロジェクトの中」）。
    /// Spotlight で探す（ホームの中だけ）
    func scatteredDerivedData() -> [Item] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/mdfind")
        p.arguments = ["-onlyin", home, "kMDItemFSName == \"DerivedData\" && kMDItemContentType == \"public.folder\""]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let skip = [home + "/Library/Developer/", home + "/Library/Autosave Information/", home + "/.Trash/"]
        var found = (String(data: data, encoding: .utf8) ?? "").split(separator: "\n").map(String.init)
            .filter { path in !skip.contains { path.hasPrefix($0) } }
        // 入れ子（DerivedData の中の DerivedData）は外側だけ
        found = found.filter { p in !found.contains { $0 != p && p.hasPrefix($0 + "/") } }
        let xcodeRunning = running.contains("com.apple.dt.Xcode")
        return found.map { path in
            onProgress?(path.replacingOccurrences(of: home, with: "~"))
            // プロジェクト：となり（build/DerivedData なら 1 つ上も）の .xcodeproj
            var dir = (path as NSString).deletingLastPathComponent
            var proj = xcodeproj(in: dir)
            if proj == nil, (dir as NSString).lastPathComponent == "build" {
                dir = (dir as NSString).deletingLastPathComponent
                proj = xcodeproj(in: dir)
            }
            let name = proj.map { ($0 as NSString).deletingPathExtension } ?? (dir as NSString).lastPathComponent
            var it = Item(category: .xcode, name: L("{0} の作業場所", name), path: path, size: sizeOf(path),
                          verdict: xcodeRunning ? .think : .safe,
                          what: L("{0} をビルドしたときの作業場所（DerivedData）。プロジェクトのフォルダーの中に作られています。", name),
                          effect: (xcodeRunning ? L("Xcode が動いているので、閉じてからにします。") : "")
                            + L("消しても、次のビルドで作り直します（1 回目は少し遅くなります）。ソースコードやプロジェクトは消えません。"),
                          appPath: nil, modified: modified(path))
            it.ownerClue = proj.map { L("となりに {0} があります（{1}）", $0, dir.replacingOccurrences(of: home, with: "~")) }
                ?? L("となりに Xcode のプロジェクトは見つかりませんでした（{0}）", dir.replacingOccurrences(of: home, with: "~"))
            return it
        }
    }

    func xcodeproj(in dir: String) -> String? {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).first { $0.hasSuffix(".xcodeproj") || $0.hasSuffix(".xcworkspace") }
    }

    func downloads() -> [Item] {
        let dir = home + "/Downloads"
        let now = Date()
        return children(dir).compactMap { path in
            let size = sizeOf(path)
            guard size >= 100_000_000 else { return nil }
            onProgress?((path as NSString).lastPathComponent)
            let used = lastUsed(path)
            let days = used.map { Int(now.timeIntervalSince($0) / 86400) }
            let when = days.map { $0 == 0 ? L("今日") : L("{0} 日前", $0) } ?? L("分かりません")
            return Item(category: .downloads, name: (path as NSString).lastPathComponent, path: path, size: size, verdict: .think,
                        what: L("ダウンロードしたもの。最後に開いたのは {0}。", when),
                        effect: L("要るかどうかはあなたにしか分からないので、初めはチェックしません。インストーラー（.dmg・.pkg）なら、入れ終わっていれば要りません。"),
                        appPath: nil, modified: used)
        }
    }

    func trash() -> [Item] {
        let p = home + "/.Trash"
        // ゴミ箱の中は、フルディスクアクセスが無いと見られない
        if (try? FileManager.default.contentsOfDirectory(atPath: p)) == nil {
            var it = Item(category: .trash, name: L("ゴミ箱（見る許可がありません）"), path: p, size: 0, verdict: .keep,
                          what: L("ゴミ箱の中を見るには、Shirabe にフルディスクアクセスを許可する必要があります。"),
                          effect: L("システム設定 → プライバシーとセキュリティ → フルディスクアクセス で Shirabe をオンにしてから、「調べなおす」を押してください。許可しなくても、ほかの場所はそのまま使えます。"),
                          appPath: nil, modified: nil)
            it.needsAccess = true
            return [it]
        }
        let size = sizeOf(p)
        guard size > 0 else { return [] }
        return [Item(category: .trash, name: L("ゴミ箱"), path: p, size: size, verdict: .keep,
                     what: L("ゴミ箱に入れたもの。"),
                     effect: L("空にすると戻せないので、Shirabe では空にしません。中を見て、要らないと決めたら Finder でゴミ箱を空にしてください。"),
                     appPath: nil, modified: nil)]
    }

    // MARK: - キャッシュの決まり

    struct Rule { let title: String; let verdict: Verdict; let what: String; let effect: String; let app: String? }

    /// よく見るものは、何のデータかを書いておく
    static let known: [String: (String, Verdict, String, String)] = [
        "Google": (L("Google（Chrome など）"), .safe, L("Google Chrome などが表示を速くするための一時データ。"),
                   L("消しても次に開くときに作り直されます。ログインやブックマークは消えません。")),
        "Homebrew": (L("Homebrew のダウンロード"), .safe, L("brew で入れたときにダウンロードした入れ物。"),
                     L("入れ終わったあとは要りません（brew cleanup と同じ）。")),
        "pip": (L("pip のキャッシュ"), .safe, L("Python の pip がダウンロードした入れ物。"), L("消しても次に pip install するときに取り直します。")),
        "Yarn": (L("Yarn のキャッシュ"), .safe, L("Yarn がダウンロードした入れ物。"), L("消しても次に取り直します。")),
        "CocoaPods": (L("CocoaPods のキャッシュ"), .safe, L("CocoaPods がダウンロードした入れ物。"), L("消しても次に取り直します。")),
        "com.spotify.client": ("Spotify", .think, L("Spotify の一時データ。"),
                               L("オフラインで聞くためにダウンロードした曲が入っていることがあります。消すとダウンロードし直しです。")),
        "Aloha": (L("Aloha（ブラウザー）"), .safe, L("Aloha ブラウザーが表示を速くするための一時データ。"),
                  L("消しても次に開くときに作り直されます。")),
    ]

    func cacheRule(_ name: String) -> Rule {
        let appURL = name.contains(".") ? NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) : nil
        let appName = appURL.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
        if inUse(name, running) {
            return Rule(title: Self.known[name]?.0 ?? appName ?? name, verdict: .keep, what: L("{0} の一時データ。", appName ?? name),
                        effect: L("いま動いているので消しません。動いている最中に消すと、表示がおかしくなることがあります。アプリを閉じてから「調べなおす」を押してください。"),
                        app: appURL?.path)
        }
        if let k = Self.known[name] {
            return Rule(title: k.0, verdict: k.1, what: k.2, effect: k.3, app: appURL?.path)
        }
        if name.hasPrefix("com.apple.") {
            return Rule(title: appName ?? name, verdict: .think, what: L("Apple の仕組み（{0}）の一時データ。", name),
                        effect: L("消してもまた作られますが、作り直す間は写真の解析・検索・音声などが遅くなることがあります。困っていなければ、そのままで。"),
                        app: appURL?.path)
        }
        if let appName {
            return Rule(title: appName, verdict: .safe, what: L("{0} が速く動くための一時データ。", appName),
                        effect: L("消しても、次に {0} を開くときに作り直されます。", appName), app: appURL?.path)
        }
        if name.contains(".") {
            return Rule(title: name, verdict: .safe, what: L("もう入っていないアプリ（{0}）の残り。", name),
                        effect: L("持ち主のアプリが見つかりません。アプリを消したあとに残ったものなので、消してよさそうです。"), app: nil)
        }
        return Rule(title: name, verdict: .think, what: L("「{0}」の一時データ。", name),
                    effect: L("何のアプリのものか分かりませんでした。中を見てから決めてください。"), app: nil)
    }

    // MARK: - ファイルの道具

    func children(_ dir: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [])
            .filter { !$0.hasPrefix(".") }
            .map { dir + "/" + $0 }
    }

    /// 調べて、結果を覚えておく
    @discardableResult
    func remember(_ path: String) -> Inspection {
        let i = inspect(path)
        memo[path] = i
        return i
    }

    /// ディスクの上の大きさ（フォルダーなら中身の合計）。調べた結果は手がかりにも使う
    func sizeOf(_ path: String) -> Int64 { remember(path).size }

    func modified(_ path: String) -> Date? {
        (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }

    /// 最後に開いた日（Spotlight の記録。無ければ変更日）
    func lastUsed(_ path: String) -> Date? {
        if let item = MDItemCreate(nil, path as CFString),
           let d = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date { return d }
        return modified(path)
    }
}

/// そのキャッシュの持ち主のアプリが動いているか。running は動いているアプリのバンドル ID と名前。
/// フォルダーの名前がバンドル ID そのもの（com.raycast.macos）のほか、Google（com.google.Chrome）・Aloha のように会社名・アプリ名のこともある
nonisolated func inUse(_ folder: String, _ running: Set<String>) -> Bool {
    let n = folder.lowercased()
    return running.contains { r in
        let r = r.lowercased()
        return r == n || (n.count >= 4 && (r.contains("." + n + ".") || r.hasPrefix(n) || r.hasSuffix("." + n)))
    }
}

/// 動いているアプリのバンドル ID と名前
func runningNames() -> Set<String> {
    Set(NSWorkspace.shared.runningApplications.flatMap { [$0.bundleIdentifier, $0.localizedName].compactMap { $0 } })
}

/// 大きさの書き方（1.4 GB など）
nonisolated func sizeText(_ n: Int64) -> String {
    n == 0 ? "0 KB" : ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
}
