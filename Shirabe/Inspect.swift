//
//  Inspect.swift
//  Shirabe（調べ）
//
//  Copyright (C) 2026  synchrium
//
//  フォルダーの中を調べて、判断の材料（手がかり）を作る：持ち主のコマンド・アプリ、中身の種類、
//  大事そうな名前のファイル、最後に使った日、大きいもの。見るだけで、何も変えない
//

import AppKit
import Foundation

/// 調べて分かった 1 つのこと
nonisolated struct Clue: Hashable {
    enum Kind { case good, warn, info }
    let kind: Kind
    let text: String

    var symbol: String {
        switch kind {
        case .good: "checkmark.circle"
        case .warn: "exclamationmark.triangle"
        case .info: "info.circle"
        }
    }
}

/// フォルダーの中を 1 回なめて分かったこと
nonisolated struct Inspection {
    var size: Int64 = 0
    var files = 0
    var newest: Date?
    /// 種類ごとの大きさ（画像・動画・データベース…）
    var kinds: [String: Int64] = [:]
    /// 大事そうな名前のファイル（見つけた順に少しだけ）
    var risky: [String] = []
    /// すぐ下のものの大きさ（大きい順に並べて使う）
    var top: [String: Int64] = [:]
    /// 大きなモデルらしいファイル
    var models: [String] = []
}

nonisolated enum Kinds {
    static let table: [(String, Set<String>)] = [
        (L("画像"), ["jpg", "jpeg", "png", "gif", "webp", "heic", "avif", "bmp", "tiff"]),
        (L("動画"), ["mp4", "mov", "webm", "m4v", "mkv", "ts"]),
        (L("音"), ["mp3", "m4a", "aac", "flac", "wav", "ogg", "opus"]),
        (L("データベース"), ["sqlite", "sqlite3", "db", "realm", "ldb", "leveldb"]),
        (L("設定"), ["json", "plist", "toml", "yaml", "yml", "ini", "conf", "cfg"]),
        (L("記録"), ["log"]),
        (L("仮想ディスク"), ["vmdk", "qcow2", "raw", "vdi", "hdd", "hds", "vhdx", "img"]),
        (L("プログラム"), ["dylib", "so", "node", "wasm", "jar", "py", "pyc", "js"]),
    ]
    static let modelExt: Set<String> = ["gguf", "safetensors", "onnx", "pt", "ckpt", "mlmodel", "mlpackage"]
    /// 名前にこれが入っていたら「大事なものかもしれない」
    static let riskyWords = ["token", "credential", "auth", "cookie", "session", "history", "conversation",
                             "secret", "password", "keychain", "config", "settings", ".env", "backup"]

    /// ファイルの頭で種類を見分ける（JPEG・PNG・GIF・WebP・HEIC・MP4/MOV・SQLite）
    static func sniff(_ u: URL) -> String {
        guard let h = try? FileHandle(forReadingFrom: u) else { return L("そのほか") }
        defer { try? h.close() }
        let b = [UInt8](h.readData(ofLength: 16))
        guard b.count >= 12 else { return L("そのほか") }
        if b[0] == 0xFF && b[1] == 0xD8 { return L("画像") }
        if b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47 { return L("画像") }
        if b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46 { return L("画像") }
        if b[0...3] == [0x52, 0x49, 0x46, 0x46] && b[8...11] == [0x57, 0x45, 0x42, 0x50] { return L("画像") }
        if b[4...7] == [0x66, 0x74, 0x79, 0x70] {   // ftyp：HEIC は画像、ほかは動画
            let brand = String(bytes: b[8...11], encoding: .ascii) ?? ""
            return ["heic", "heix", "mif1", "avif"].contains(brand) ? L("画像") : L("動画")
        }
        if b[0...5] == [0x53, 0x51, 0x4C, 0x69, 0x74, 0x65] { return L("データベース") }
        if b[0] == 0x7B || b[0] == 0x5B { return L("設定") }   // { [ で始まる＝JSON らしい
        return L("そのほか")
    }

    static func of(_ ext: String) -> String {
        table.first { $0.1.contains(ext) }?.0 ?? L("そのほか")
    }
}

nonisolated extension Scanner {
    /// フォルダー（またはファイル）を 1 回なめて、大きさと手がかりの材料を集める
    func inspect(_ path: String) -> Inspection {
        var ins = Inspection()
        let url = URL(fileURLWithPath: path)
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey, .isDirectoryKey, .contentModificationDateKey]
        if let v = try? url.resourceValues(forKeys: Set(keys)), v.isDirectory != true {
            ins.size = Int64(v.totalFileAllocatedSize ?? 0)
            ins.files = 1
            ins.newest = v.contentModificationDate
            return ins
        }
        guard let en = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys, options: [],
                                                      errorHandler: { _, _ in true }) else { return ins }
        let base = url.standardizedFileURL.path.count + 1
        var sniffed: [String: Int] = [:]
        for case let u as URL in en {
            autoreleasepool {
                guard let v = try? u.resourceValues(forKeys: Set(keys)) else { return }
                let rel = String(u.standardizedFileURL.path.dropFirst(base))
                let first = rel.split(separator: "/").first.map(String.init) ?? rel
                let lower = u.lastPathComponent.lowercased()
                if ins.risky.count < 8, Kinds.riskyWords.contains(where: { lower.contains($0) }) { ins.risky.append(rel) }
                guard v.isRegularFile == true else { return }
                let n = Int64(v.totalFileAllocatedSize ?? 0)
                ins.size += n
                ins.files += 1
                ins.top[first, default: 0] += n
                if let d = v.contentModificationDate, d > (ins.newest ?? .distantPast) { ins.newest = d }
                let ext = u.pathExtension.lowercased()
                // 拡張子の無いファイル（キャッシュによくある）は、頭の数バイトで種類を見分ける
                // （全部読むと遅いので 300 個まで。そのあとは、それまでにいちばん多かった種類とみなす）
                let kind: String
                if !ext.isEmpty { kind = Kinds.of(ext) }
                else if sniffed.values.reduce(0, +) < 300 { kind = Kinds.sniff(u); sniffed[kind, default: 0] += 1 }
                else { kind = sniffed.max { $0.value < $1.value }?.key ?? L("そのほか") }
                ins.kinds[kind, default: 0] += n
                if (Kinds.modelExt.contains(ext) || (ext == "bin" && n > 100_000_000)), ins.models.count < 5 { ins.models.append(rel) }
            }
        }
        return ins
    }

    /// 調べた材料から、画面に出す手がかりを作る
    func clues(for item: Item, _ ins: Inspection, owner: String?) -> [Clue] {
        var out: [Clue] = []
        if let owner { out.append(Clue(kind: .info, text: owner)) }
        if ins.files > 1 {
            let kinds = ins.kinds.filter { $0.value > 0 }.sorted { $0.value > $1.value }.prefix(3)
                .map { "\($0.key) \(sizeText($0.value))" }.joined(separator: L("・"))
            out.append(Clue(kind: .info, text: L("中身：ファイル {0} 個（{1}）", ins.files.formatted(), kinds)))
        }
        if let d = ins.newest {
            let days = Int(Date().timeIntervalSince(d) / 86400)
            out.append(Clue(kind: days > 180 ? .good : .info,
                            text: days == 0 ? L("最後に書き換わったのは今日（いまも使われています）")
                                : days > 180 ? L("最後に書き換わったのは {0} 日前（半年以上使われていません）", days)
                                : L("最後に書き換わったのは {0} 日前", days)))
        }
        if !ins.models.isEmpty {
            out.append(Clue(kind: .warn, text: L("大きなモデルらしいファイルがあります（{0}）。消すとダウンロードし直しで、時間がかかります", ins.models.prefix(2).joined(separator: L("、")))))
        }
        if !ins.risky.isEmpty {
            out.append(Clue(kind: .warn, text: L("大事なものかもしれない名前のファイルがあります：{0}{1}", ins.risky.prefix(3).joined(separator: L("、")), ins.risky.count > 3 ? L(" ほか") : "")))
        } else if ins.files > 0 {
            out.append(Clue(kind: .good, text: L("設定・履歴・ログイン情報らしい名前のファイルは見つかりませんでした")))
        }
        if let db = ins.kinds[L("データベース")], db > 0 {
            out.append(Clue(kind: .warn, text: L("データベース（{0}）が入っています。一時データのこともありますが、記録が入っていることもあります", sizeText(db))))
        }
        return out
    }

    /// 同じ名前のコマンドやアプリがあるか（持ち主の手がかり）
    func owner(of name: String) -> (text: String, found: Bool) {
        let n = name.lowercased()
        let dirs = ["/opt/homebrew/bin", "/usr/local/bin", home + "/.local/bin", home + "/bin", home + "/.cargo/bin", "/usr/bin"]
        for d in dirs where FileManager.default.isExecutableFile(atPath: d + "/" + n) {
            return (L("同じ名前のコマンドがあります：{0}/{1}", d.replacingOccurrences(of: home, with: "~"), n), true)
        }
        let apps = ((try? FileManager.default.contentsOfDirectory(atPath: "/Applications")) ?? [])
            .filter { $0.hasSuffix(".app") && $0.lowercased().replacingOccurrences(of: " ", with: "").contains(n) }
        if let a = apps.first { return (L("同じ名前のアプリがあります：{0}", a.replacingOccurrences(of: ".app", with: "")), true) }
        return (L("同じ名前のコマンドやアプリは見つかりませんでした（もう使っていない道具の残りかもしれません）"), false)
    }

    // MARK: - ~/.cache を道具ごとに

    /// よく見る道具の説明（~/.cache の中の名前）
    static let dotCacheKnown: [String: (String, Verdict, String, String)] = [
        "matome": (L("matome（TUI）の画像"), .safe, L("matome が記事の画像をためておく場所。"), L("消しても、次に記事を開くときに取り直します。")),
        "matome-mac": (L("matome（Mac）の画像"), .safe, L("matome の Mac 版が記事の画像をためておく場所。"), L("消しても、次に記事を開くときに取り直します。")),
        "m5ch": (L("m5ch の画像"), .safe, L("m5ch が画像・動画をためておく場所。"), L("消しても、次に開くときに取り直します。")),
        "codex-runtimes": (L("Codex の実行環境"), .think, L("OpenAI の Codex（コマンドの AI）が使う実行環境。"),
                           L("Codex をもう使っていなければ要りません。使っているなら、消すと次に起動するときに取り直します。")),
        "claude": (L("Claude Code の一時置き場"), .safe, L("Claude Code が作業の途中で使う一時置き場。"),
                   L("会話はここには入っていません（Claude Code の会話は ~/.claude/projects に、Claude のアプリの会話はアカウントにあります）。消しても困りません。")),
        "huggingface": (L("Hugging Face のモデル"), .think, L("AI のモデル（大きなファイル）をダウンロードしておく場所。"),
                        L("消すと、使うときにダウンロードし直しです（数 GB で時間がかかることがあります）。")),
        "pip": (L("pip のキャッシュ"), .safe, L("Python の pip がダウンロードした入れ物。"), L("消しても次に取り直します。")),
        "uv": (L("uv のキャッシュ"), .safe, L("Python の uv がダウンロードした入れ物。"), L("消しても次に取り直します。")),
        "nvim": (L("Neovim のキャッシュ"), .safe, L("Neovim とプラグインの一時データ。"), L("消しても作り直されます（設定は ~/.config にあるので消えません）。")),
        "yazi": (L("yazi のキャッシュ"), .safe, L("yazi のプレビューの一時データ。"), L("消しても作り直されます。")),
        "gitstatus": (L("gitstatus（p10k）"), .safe, L("プロンプト（p10k）が使う道具。"), L("消すと、次にターミナルを開いたときに取り直します。")),
        "gh": (L("GitHub CLI のキャッシュ"), .safe, L("gh の一時データ。"), L("消しても困りません（ログインは別の場所）。")),
        "yt-dlp": (L("yt-dlp のキャッシュ"), .safe, L("yt-dlp の一時データ。"), L("消しても困りません。")),
        "ms-playwright": (L("Playwright のブラウザー"), .think, L("テストの道具が使うブラウザー本体。"), L("消すと、次にテストするときにダウンロードし直しです。")),
        "puppeteer": (L("Puppeteer のブラウザー"), .think, L("テストの道具が使うブラウザー本体。"), L("消すと、次に使うときにダウンロードし直しです。")),
    ]

    func dotCache() -> [Item] {
        let dir = home + "/.cache"
        return ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).compactMap { name in
            let path = dir + "/" + name
            onProgress?(name)
            let ins = remember(path)
            let known = Self.dotCacheKnown[name]
            let own = owner(of: name.components(separatedBy: CharacterSet(charactersIn: "-_.")).first ?? name)
            var v = known?.1 ?? .think
            var effect = known?.3 ?? L("何の道具のものか、はっきり分かりませんでした。下の「調べた手がかり」を見て決めてください。")
            // 知らない道具：持ち主がいなくて、大事そうなファイルも無く、半年使われていなければ「消してよい」
            if known == nil, !own.found, ins.risky.isEmpty, ins.models.isEmpty,
               let d = ins.newest, Date().timeIntervalSince(d) > 180 * 86400 {
                v = .safe
                effect = L("持ち主の道具が見つからず、半年以上使われていません。大事そうなファイルもありません。")
            }
            return Item(category: .developer, name: known?.0 ?? L("{0}（~/.cache）", name), path: path, size: ins.size, verdict: v,
                        what: known?.2 ?? L("コマンドの道具「{0}」の一時データ（~/.cache/{1}）。", name, name), effect: effect,
                        appPath: nil, modified: ins.newest, ownerClue: known == nil ? own.text : nil)
        }
    }
}

/// 調べた結果を覚えておく（大きさを数えるときに 1 回なめたものを、手がかりにも使う）
nonisolated final class InspectionMemo: @unchecked Sendable {
    private var d: [String: Inspection] = [:]
    private let lock = NSLock()
    subscript(_ p: String) -> Inspection? {
        get { lock.lock(); defer { lock.unlock() }; return d[p] }
        set { lock.lock(); d[p] = newValue; lock.unlock() }
    }
}
