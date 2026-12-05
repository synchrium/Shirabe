//
//  Leftovers.swift
//  Shirabe（調べ）
//
//  Copyright (C) 2026  synchrium
//
//  消したアプリの残り：アプリ本体はもう無いのに、~/Library に設定や保存場所が残っているもの。
//  「試しに入れて消したつもり」のアプリも、ここで分かる。アプリごとに 1 つにまとめる
//

import AppKit
import Foundation

nonisolated extension Scanner {
    /// アプリの ID の名前が付いた場所を探す ~/Library の中（キャッシュは「アプリのキャッシュ」で見るので入れない）
    static let leftoverPlaces = ["Containers", "Group Containers", "Application Support", "Preferences",
                                 "Saved Application State", "HTTPStorages", "WebKit", "Application Scripts", "Logs"]

    func leftovers() -> [Item] {
        let lib = home + "/Library/"
        let installed = installedBundleIDs()
        let vendors = Set(installed.map { vendor(of: $0) })
        // ID ごとに、残っている場所を集める
        var groups: [String: (id: String, paths: [String])] = [:]
        for place in Self.leftoverPlaces {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: lib + place)) ?? [] {
                guard let id = bundleID(from: name, in: place) else { continue }
                let l = id.lowercased()
                // Sparkle（たくさんのアプリが使う更新の部品）は、どのアプリのものか決められないので出さない
                if l.contains("sparkle-project") { continue }
                if owned(id, installed) { continue }
                // 入っている会社のアプリの部品（XPC・ヘルパー・拡張など）は、そのアプリの中にあるので出さない
                if vendors.contains(vendor(of: id)), Self.partWords.contains(where: { l.contains($0) }) { continue }
                // その会社のアプリが 1 つも入っていなければ、会社ごとに 1 つにまとめる（Wacom の部品がバラバラに出ないように）
                let key = vendors.contains(vendor(of: id)) ? groupKey(of: id) : "vendor:" + vendor(of: id)
                groups[key, default: (id, [])].paths.append(lib + place + "/" + name)
            }
        }
        let receipts = pkgReceipts()
        let system = systemComponents()
        var out: [Item] = []
        for (key, g) in groups {
            if inUse(key, running) || inUse(g.id, running) { continue }
            onProgress?(g.id)
            var size: Int64 = 0
            var newest: Date?
            var risky = false
            var tops: [TopEntry] = []
            for p in g.paths {
                let ins = remember(p)
                size += ins.size
                if let d = ins.newest, d > (newest ?? .distantPast) { newest = d }
                if (ins.kinds[L("データベース")] ?? 0) > 1_000_000 || ins.size > 1_000_000_000 { risky = true }
                tops.append(TopEntry(name: p.replacingOccurrences(of: home + "/", with: "~/"), size: ins.size))
            }
            let byVendor = key.hasPrefix("vendor:")
            let ids = Set(g.paths.compactMap { p -> String? in
                let place = Self.leftoverPlaces.first { p.contains("/Library/\($0)/") } ?? ""
                return bundleID(from: (p as NSString).lastPathComponent, in: place)
            })
            let name = byVendor && ids.map(product(of:)).count > 1 && Set(ids.map(product(of:))).count > 1
                ? vendorName(g.id) : appName(for: g.id, paths: g.paths)
            // システムの場所（ドライバー・常駐する部品）とインストーラーの記録
            let co = vendor(of: g.id)
            let sys = system.filter { $0.vendor == co }
            let rec = receipts.filter { $0.lowercased().hasPrefix(co + ".") }
            let sameVendor = vendors.contains(vendor(of: g.id))
            // グループの保存場所だけのものは、別の ID のアプリが使っていることがある（azooKey など）
            let groupOnly = g.paths.allSatisfy { $0.contains("/Group Containers/") }
            let v: Verdict = sameVendor || risky || groupOnly || !sys.isEmpty ? .think : .safe
            let when = newest.map { L("最後に使ったのは {0}", $0.fmt(date: .abbreviated, time: .omitted)) }
            var it = Item(category: .leftovers, name: L("{0} の残り", name), path: g.paths[0], size: size, verdict: v,
                          what: L("もう入っていないアプリ「{0}」（{1}）の設定や保存場所。{2} か所に残っています。", name, g.id, g.paths.count),
                          effect: !sys.isEmpty
                            ? L("システムの場所（/Library）にも部品が残っています（{0}{1}）。ドライバーや常駐する部品は、ふつうのファイルと違って管理者のパスワードが要り、消し方を間違えると困ることがあるので、Shirabe では消しません。メーカーの削除アプリで消すのが正しい方法です（分からなければ「AI に聞く」で）。ここにある設定のかけら（{2} か所）は、ゴミ箱に入れて構いません。", sys.prefix(3).map(\.name).joined(separator: L("、")), sys.count > 3 ? L(" ほか") : "", g.paths.count)
                            : groupOnly
                            ? L("アプリどうしで分け合う保存場所です。入っているアプリが、別の名前でこれを使っていることがあります。心当たりが無ければ「AI に聞く」で調べてみてください。")
                            : sameVendor
                            ? L("同じ会社のアプリが入っているので、そのアプリが使っているかもしれません。中を見てから決めてください。")
                            : risky ? L("データ（記録やデータベース）が入っています。また使うかもしれないなら残しておきます。")
                            : L("アプリ本体はもう Mac にありません。使わないなら消してよいです（また入れ直すときに設定を引き継ぎたいなら、残しておく手もあります）。"),
                          appPath: nil, modified: newest)
            it.extraPaths = Array(g.paths.dropFirst())
            it.ownerClue = ([when].compactMap { $0 } + [sameVendor ? L("同じ会社（{0}）のアプリが入っています", vendor(of: g.id)) : L("この ID のアプリは、Mac のどこにも見つかりませんでした")])
                .joined(separator: L("・"))
            it.leftoverTop = tops.sorted { $0.size > $1.size } + sys.map { TopEntry(name: $0.path + L("（システムの場所。Shirabe では消しません）"), size: 0) }
            // ドライバーなどの手がかり：システムの場所に残っているか・インストーラーの記録
            if !rec.isEmpty || !sys.isEmpty {
                it.extraClues.append(sys.isEmpty
                    ? Clue(kind: .good, text: L("ドライバーや常駐する部品（/Library）は見つかりませんでした。本体はちゃんと消えていて、残っているのは設定のかけらだけです"))
                    : Clue(kind: .warn, text: L("システムの場所に部品が {0} 個残っています。メーカーの削除アプリで消してください", sys.count)))
            }
            if !rec.isEmpty {
                it.extraClues.append(Clue(kind: .info, text: L("インストーラーの記録が残っています（{0}）。macOS が「入れた」と覚えているメモで、消さなくても困りません", rec.prefix(2).joined(separator: L("、")))))
            }
            out.append(it)
        }
        out += deadLaunchAgents()
        return out
    }

    /// ログインのたびに動こうとしているのに、動かすものがもう無い（~/Library/LaunchAgents）
    func deadLaunchAgents() -> [Item] {
        let dir = home + "/Library/LaunchAgents"
        return children(dir).filter { $0.hasSuffix(".plist") }.compactMap { p in
            guard let d = NSDictionary(contentsOfFile: p) else { return nil }
            let prog = (d["Program"] as? String) ?? (d["ProgramArguments"] as? [String])?.first
            guard let prog, prog.hasPrefix("/"), !FileManager.default.fileExists(atPath: prog) else { return nil }
            let label = d["Label"] as? String ?? (p as NSString).lastPathComponent
            var it = Item(category: .leftovers, name: L("ログインのときに動く設定（{0}）", label), path: p, size: remember(p).size,
                          verdict: .safe,
                          what: L("Mac にログインするたびに「{0}」を動かす設定。", prog.replacingOccurrences(of: home, with: "~")),
                          effect: L("動かすものがもう Mac にありません（アプリを消したあとに残った設定です）。消しても困りません。次のログインから、動かそうとしなくなります。"),
                          appPath: nil, modified: modified(p))
            it.ownerClue = L("動かすもの（{0}）は見つかりませんでした", (prog as NSString).lastPathComponent)
            return it
        }
    }

    // MARK: - システムの場所・インストーラーの記録

    struct SystemPart { let vendor: String; let name: String; let path: String }

    /// システムの場所（/Library）のドライバー・常駐する部品。会社ごとに分ける（Apple のものは入れない）
    func systemComponents() -> [SystemPart] {
        var out: [SystemPart] = []
        let dirs = ["/Library/LaunchAgents", "/Library/LaunchDaemons", "/Library/PrivilegedHelperTools", "/Library/Extensions",
                    "/Library/PreferencePanes", "/Library/Audio/Plug-Ins/HAL", "/Library/Input Methods"]
        for d in dirs {
            for n in (try? FileManager.default.contentsOfDirectory(atPath: d)) ?? [] {
                let base = ["plist", "kext", "prefPane", "driver", "app", "bundle"].reduce(n) { $0.hasSuffix("." + $1) ? String($0.dropLast($1.count + 1)) : $0 }
                guard let id = bundleID(from: base, in: "") else { continue }
                out.append(SystemPart(vendor: vendor(of: id), name: n, path: d + "/" + n))
            }
        }
        return out
    }

    /// インストーラー（pkg）の記録の ID
    func pkgReceipts() -> [String] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/pkgutil")
        p.arguments = ["--pkgs"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (String(data: data, encoding: .utf8) ?? "").split(separator: "\n").map(String.init)
            .filter { !$0.hasPrefix("com.apple.") }
    }

    /// 会社の名前（com.wacom → Wacom）
    func vendorName(_ id: String) -> String {
        let known = ["wacom": "Wacom", "parallels": "Parallels", "microsoft": "Microsoft", "adobe": "Adobe", "google": "Google",
                     "figma": "Figma", "logitech": L("Logicool（Logitech）"), "openai": "OpenAI", "amazon": "Amazon", "vmware": "VMware"]
        let c = id.lowercased().split(separator: ".").dropFirst().first.map(String.init) ?? id
        return known[c] ?? (c.prefix(1).uppercased() + c.dropFirst())
    }

    // MARK: - ID の扱い

    /// 場所の中の名前からアプリの ID を取り出す（ID らしくないもの・Apple のものは nil）
    func bundleID(from name: String, in place: String) -> String? {
        var n = name
        for suf in [".plist", ".savedState", ".binarycookies"] where n.hasSuffix(suf) { n = String(n.dropLast(suf.count)) }
        if place == "Group Containers" {
            // 「チーム ID.」「group.」を外す（4C6364ACXT.com.parallels.toolbox → com.parallels.toolbox）
            let parts = n.split(separator: ".").map(String.init)
            if let f = parts.first, f.count == 10, f == f.uppercased(), f.allSatisfy({ $0.isLetter || $0.isNumber }) { n = parts.dropFirst().joined(separator: ".") }
            if n.hasPrefix("group.") { n = String(n.dropFirst(6)) }
        }
        let parts = n.split(separator: ".")
        guard parts.count >= 3, let tld = parts.first?.lowercased(),
              ["com", "org", "net", "io", "jp", "dev", "app", "co", "de", "me", "us", "uk", "fr", "ru", "cn", "tv", "info"].contains(tld) else { return nil }
        let l = n.lowercased()
        if l.hasPrefix("com.apple.") || l.hasPrefix("io.github.synchrium.shirabe") { return nil }
        if n.contains(" ") { return nil }
        return n
    }

    /// 入っているアプリの中の部品らしい名前
    static let partWords = ["xpc", "helper", "service", "extension", "widget", "agent", "sandbox", "host", "launcher",
                            "updater", "finder", "fileprovider", "reporter", "respawn", "login"]

    /// まとめる単位：ふつうは製品（com.parallels.desktop）。個人のドメイン（com.gmail.名前.アプリ）は 4 つ目まで
    func groupKey(of id: String) -> String {
        let parts = id.lowercased().split(separator: ".")
        let personal: Set<String> = ["gmail", "yahoo", "outlook", "icloud", "me", "hotmail", "github"]
        if parts.count >= 4, personal.contains(String(parts[1])) { return parts.prefix(4).joined(separator: ".") }
        return parts.prefix(3).joined(separator: ".")
    }

    /// 会社（com.parallels）
    func vendor(of id: String) -> String {
        let parts = id.lowercased().split(separator: ".")
        // io.github.名前・com.gmail.名前 のような個人のものは、名前までを会社とみなす
        let personal: Set<String> = ["gmail", "yahoo", "outlook", "icloud", "me", "hotmail", "github"]
        return parts.prefix(parts.count >= 3 && personal.contains(String(parts[1])) ? 3 : 2).joined(separator: ".")
    }
    /// 製品（com.parallels.desktop）
    func product(of id: String) -> String { id.lowercased().split(separator: ".").prefix(3).joined(separator: ".") }

    /// 入っているアプリが持ち主か（ID が同じ・どちらかがもう片方の頭・製品が同じ）
    func owned(_ id: String, _ installed: Set<String>) -> Bool {
        let l = id.lowercased(), p = product(of: id)
        if NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) != nil { return true }
        return installed.contains { i in i == l || l.hasPrefix(i + ".") || i.hasPrefix(l + ".") || product(of: i) == p }
    }

    /// この Mac に入っているアプリの ID（アプリのフォルダー・入力ソース・ほかのアプリの中のもの）。小文字で
    func installedBundleIDs() -> Set<String> {
        var ids = Set<String>()
        let roots = ["/Applications", home + "/Applications", "/System/Applications", "/Library/Input Methods",
                     home + "/Library/Input Methods", "/Library/PreferencePanes", home + "/Library/PreferencePanes"]
        for r in roots {
            guard let en = FileManager.default.enumerator(at: URL(fileURLWithPath: r), includingPropertiesForKeys: nil,
                                                          options: [.skipsHiddenFiles]) else { continue }
            for case let u as URL in en {
                let ext = u.pathExtension
                guard ["app", "appex", "prefPane", "xpc", "framework"].contains(ext) else { continue }
                if let id = Bundle(url: u)?.bundleIdentifier { ids.insert(id.lowercased()) }
                en.skipDescendants()   // アプリの中までは見ない（遅いので。中の部品は「製品が同じ」で持ち主と分かる）
            }
        }
        return ids
    }

    /// よく見る ID の名前（ID からは分かりにくいもの）
    static let knownNames: [String: String] = [
        "com.openai.chat": "ChatGPT", "com.amazon.kindle": "Kindle", "com.microsoft.onedrive": "OneDrive",
        "com.microsoft.sharepoint-mac": "SharePoint", "com.google.keystone": L("Google の自動更新（Keystone）"),
        "com.amplitude.storage": L("Amplitude（アプリの利用統計の部品）"), "com.bugsnag.bugsnag": L("Bugsnag（アプリの不具合の報告の部品）"),
        "org.xquartz.x11": "XQuartz", "com.github.atom": "Atom", "com.github.githubclient": "GitHub Desktop",
        "net.mimikaki.mi": "mi", "io.macfuse.preferencepanes": "macFUSE", "com.figma.agent": L("Figma（フォントの部品）"),
        "com.figma.desktop": "Figma", "com.adobe.armdchelper": L("Adobe の自動更新"), "com.adobe.armdc": L("Adobe の自動更新"),
        "com.xamarin.visualstudioformacinstaller": L("Visual Studio for Mac のインストーラー"), "com.crisp.app": "Crisp",
        "com.electron.docker-frontend": "Docker Desktop", "com.parallels.desktop": "Parallels Desktop",
        "com.parallels.webinstaller": L("Parallels のインストーラー"), "com.isaacmarovitz.whisky": "Whisky",
        "com.wacom.wacomtablet": L("Wacom のドライバー"), "net.java.openjdk": L("Java（OpenJDK）"),
    ]

    /// アプリの名前：よく見るもの → 保存場所（Containers）に残った本当の名前 → ID から
    func appName(for id: String, paths: [String] = []) -> String {
        let l = id.lowercased()
        if let k = Self.knownNames.first(where: { l == $0.key || l.hasPrefix($0.key + ".") })?.value { return k }
        for p in paths where p.contains("/Containers/") {
            let meta = NSDictionary(contentsOfFile: p + "/.com.apple.containermanagerd.metadata.plist")
            let info = meta?["MCMMetadataInfoPlist"] as? NSDictionary
            if let n = (info?["CFBundleDisplayName"] ?? info?["CFBundleName"]) as? String, !n.isEmpty { return n }
        }
        let parts = id.split(separator: ".").map(String.init)
        let generic: Set<String> = ["mac", "macos", "osx", "app", "desktop", "client", "helper", "agent", "storage",
                                    "setup", "console", "chat", "main", "preferencepanes", "dua", "installer"]
        let personal: Set<String> = ["gmail", "yahoo", "outlook", "icloud", "me", "hotmail", "github"]
        let start = parts.count >= 4 && personal.contains(parts[1].lowercased()) ? 3 : 2   // com.gmail.名前.アプリ
        let pick = parts.dropFirst(start).first { !generic.contains($0.lowercased()) }
        if let pick { return pick.prefix(1).uppercased() + pick.dropFirst() }
        // 中身の分からない名前（agent など）しかないときは、会社の名前を添える
        let co = parts.count > 1 ? parts[1].prefix(1).uppercased() + parts[1].dropFirst() : id
        return L("{0}（{1}）", co, parts.last ?? "")
    }
}
