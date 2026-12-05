//
//  Demo.swift
//  Shirabe（調べ）
//
//  Copyright (c) 2026  synchrium
//
//  README のスクショ用の「見本モード」。起動のときに -ShirabeDemo YES を付けたときだけ、
//  この Mac を調べる代わりに見本の項目を並べる（ゴミ箱には何も入れない）。
//  -ShirabeShot <フォルダー> も付けると、窓を画像にして保存して終わる（画面の撮影の許可は要らない）。
//  ふだんの起動では使わない。
//

import AppKit
import SwiftUI

enum Demo {
    static var on: Bool { UserDefaults.standard.bool(forKey: "ShirabeDemo") }
    static var shotDir: String? { UserDefaults.standard.string(forKey: "ShirabeShot") }

    private static func t(_ ja: String, _ en: String) -> String { Lang.current == "en" ? en : ja }
    private static let gb: Int64 = 1_000_000_000
    private static let mb: Int64 = 1_000_000
    private static let home = NSHomeDirectory()
    private static func ago(_ days: Double) -> Date { Date().addingTimeInterval(-days * 86400) }

    // MARK: 見本モードの「ゴミ箱に入れる」（本物には触らない。GIF で流れを見せるための見せかけ）

    /// 見本の「この Mac の空き」（ゴミ箱に入れると増え、元に戻すと減る）
    static var free: Int64 = 81_280 * mb
    static let total: Int64 = 494_380 * mb
    /// 見せかけでゴミ箱に入れたもの：元の場所 → ゴミ箱の中の場所
    static var trashed: [String: String] = [:]
    /// 元に戻したあとに一覧を並べ直す（Model が入れる）
    static var onRestore: (() -> Void)?

    /// ゴミ箱に入っているように見せる場所か（履歴の「元に戻す」「もうありません」の表示に使う）
    static func inTrash(_ p: String) -> Bool { trashed.values.contains(p) }

    /// 見せかけでゴミ箱へ。ゴミ箱の中の場所を返す
    static func trash(_ it: Item) -> [String] {
        free += it.size
        return it.allPaths.map { p in
            let t = home + "/.Trash/" + (p as NSString).lastPathComponent
            trashed[p] = t
            return t
        }
    }

    /// 見せかけで元に戻す。戻した数を返す
    static func restore(_ e: LogEntry) -> Int {
        var n = 0
        for p in e.paths where trashed[p] != nil { trashed[p] = nil; n += 1 }
        if n > 0 { free -= e.size }
        return n
    }

    /// 見せかけでゴミ箱に入れたものは並べない
    static func items() -> [Item] { allItems().filter { trashed[$0.path] == nil } }

    private static func allItems() -> [Item] {
        func it(_ c: Category, _ name: String, _ path: String, _ size: Int64, _ v: Verdict, _ what: String, _ effect: String,
                app: String? = nil, days: Double = 0, clues: [Clue] = [], top: [TopEntry] = []) -> Item {
            var x = Item(category: c, name: name, path: home + "/" + path, size: size, verdict: v, what: what, effect: effect,
                         appPath: app.flatMap { FileManager.default.fileExists(atPath: $0) ? $0 : nil }, modified: ago(days))
            x.clues = clues
            x.top = top
            return x
        }
        let notSecret = Clue(kind: .good, text: t("設定・履歴・ログイン情報らしい名前のファイルは見つかりませんでした",
                                                  "No files that look like settings, history, or sign-in data"))
        return [
            it(.caches, "Google Chrome", "Library/Caches/Google/Chrome", 3_400 * mb, .safe,
               t("Chrome が、見たページの画像や部品をためておく場所。", "Where Chrome keeps images and parts of pages you visited."),
               t("消しても、次にページを開くときに取り直します。ブックマークやパスワードは消えません。",
                 "Pages will load them again next time. Bookmarks and passwords are not affected."),
               app: "/Applications/Google Chrome.app", days: 0,
               clues: [Clue(kind: .info, text: t("中身：ファイル 24,310 個（画像 2.1 GB・そのほか 1.3 GB）", "Contents: 24,310 files (images 2.1 GB, other 1.3 GB)")),
                       Clue(kind: .info, text: t("最後に書き換わったのは今日（いまも使われています）", "Last changed today (still in use)")), notSecret],
               top: [TopEntry(name: "Default", size: 3_100 * mb), TopEntry(name: "Profile 1", size: 280 * mb), TopEntry(name: "GrShaderCache", size: 20 * mb)]),
            it(.caches, "Slack", "Library/Caches/com.tinyspeck.slackmacgap", 1_250 * mb, .safe,
               t("Slack が、画像や添付ファイルの見本をためておく場所。", "Where Slack keeps images and attachment previews."),
               t("消しても、次に開くときに取り直します。メッセージは消えません。", "They load again next time. Your messages are not affected."),
               app: "/Applications/Slack.app", days: 1, clues: [notSecret]),
            it(.caches, "Spotify", "Library/Caches/com.spotify.client", 980 * mb, .safe,
               t("Spotify が、聴いた曲をためておく場所。", "Where Spotify keeps songs you played."),
               t("消しても困りません。次に聴くときにまた読み込みます（オフライン用にダウンロードした曲は別の場所です）。",
                 "Nothing breaks. Songs load again when you play them (offline downloads are kept elsewhere)."),
               app: "/Applications/Spotify.app", days: 2, clues: [notSecret]),
            it(.xcode, t("Xcode の作業場所（12 個）", "Xcode build folders (12)"), "Library/Developer/Xcode/DerivedData", 6_890 * mb, .safe,
               t("Xcode がビルドの途中のものを置く場所。", "Where Xcode keeps intermediate build files."),
               t("消しても、次のビルドで作り直します（最初の 1 回だけ時間がかかります）。", "The next build recreates them (that first build takes longer)."),
               days: 0, clues: [notSecret]),
            it(.developer, t("npm のキャッシュ", "npm cache"), ".npm/_cacache", 2_180 * mb, .safe,
               t("npm がダウンロードした部品をためておく場所。", "Where npm keeps packages it downloaded."),
               t("消しても、次に npm install するときに取り直します。", "npm downloads them again on the next install."), days: 5, clues: [notSecret]),
            it(.developer, t("Homebrew のダウンロード", "Homebrew downloads"), "Library/Caches/Homebrew", 1_420 * mb, .safe,
               t("Homebrew が入れるときにダウンロードしたもの。", "Files Homebrew downloaded while installing."),
               t("入れ終わったものなので、消しても困りません。", "They are already installed, so removing these is fine."), days: 12, clues: [notSecret]),
            it(.developer, t("Docker の仮想ディスク", "Docker virtual disk"), "Library/Containers/com.docker.docker/Data/vms", 18_200 * mb, .think,
               t("Docker のコンテナやイメージが入っている大きなファイル。", "A large file that holds Docker containers and images."),
               t("消すと、作ったコンテナやイメージも全部消えます。Docker を使っていなければ、Docker の設定から消すのが安全です。",
                 "Removing it deletes all your containers and images. If you no longer use Docker, reset it from Docker's settings instead."),
               days: 40),
            it(.system, t("プリンターのドライバー", "Printer driver"), "Library/Printers/ExamplePrinter", 4_600_000, .keep,
               t("プリンターを使うための部品。", "Software your printer needs to work."),
               t("消すとプリンターが使えなくなります。消すなら、プリンターの会社の削除アプリで。",
                 "Your printer would stop working. To remove it, use the printer maker's uninstaller."), days: 300),
            it(.logs, t("アプリの記録（ログ）", "App logs"), "Library/Logs", 310 * mb, .safe,
               t("アプリが、何をしたかを書き残す場所。", "Where apps write down what they did."),
               t("困ったときに調べる手がかりですが、古いものは消しても困りません。", "Useful when something goes wrong, but old ones are safe to remove."), days: 3),
            it(.leftovers, t("Zoom（消したアプリの残り）", "Zoom (left behind)"), "Library/Application Support/zoom.us", 640 * mb, .think,
               t("消した Zoom が残していった設定や記録。", "Settings and records left behind by Zoom after you removed it."),
               t("Zoom をまた使うなら残しておくと、設定がそのまま使えます。", "Keep it if you might use Zoom again; your settings will still be there."), days: 120),
            it(.forgotten, t("iPhone のバックアップ", "iPhone backup"), "Library/Application Support/MobileSync/Backup", 21_600 * mb, .think,
               t("Finder で取った iPhone のバックアップ。", "An iPhone backup made in Finder."),
               t("ほかにバックアップが無いなら残してください。新しい iPhone に移ったあとなら、古いものは消せます。",
                 "Keep it if it's your only backup. Old backups from a previous iPhone can go."), days: 210),
            it(.downloads, "macOS-installer.dmg", "Downloads/macOS-installer.dmg", 13_100 * mb, .think,
               t("ダウンロードしたディスクイメージ。", "A disk image you downloaded."),
               t("中身を入れ終わっていれば、消しても困りません。", "If you've already installed what's inside, you can remove it."), days: 60),
            it(.trash, t("ゴミ箱", "Trash"), ".Trash", 850 * mb, .keep,
               t("ゴミ箱に入っているもの。", "Things in the Trash."),
               t("Finder で「ゴミ箱を空にする」と、空きになります。", "Empty the Trash in Finder to free the space."), days: 1),
        ]
    }

    /// 見本モードのスクショ：窓を画像にして保存して終わる
    @MainActor static func shoot(_ model: Model) async {
        guard let dir = shotDir else { return }
        let lang = Lang.current
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        func save(_ name: String) async {
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard let w = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }), let v = w.contentView else { return }
            // 窓の枠（タイトルバー）ごと撮る
            let frameView = v.superview ?? v
            guard let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { return }
            frameView.cacheDisplay(in: frameView.bounds, to: rep)
            if let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(name)-\(lang).png"))
            }
        }
        model.place = .all
        model.selected = model.items.first?.id
        await save("main")
        model.place = .cat(.developer)
        model.selected = model.shown.first(where: { $0.verdict == .think })?.id
        await save("developer")
        NSApp.terminate(nil)
    }
}
