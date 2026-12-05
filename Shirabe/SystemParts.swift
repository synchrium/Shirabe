//
//  SystemParts.swift
//  Shirabe（調べ）
//
//  Copyright (C) 2026  synchrium
//
//  ドライバー・常駐する部品：/Library などに入っている、裏でずっと動く部品やドライバーを会社ごとに一覧にする。
//  管理者のパスワードが要る場所で、消し方を間違えると困ることがあるので、Shirabe では消さない（メーカーの削除アプリへ案内）
//

import AppKit
import Foundation

nonisolated extension Scanner {
    /// 種類ごとの場所と、ふつうの言葉での名前
    static let systemPlaces: [(String, String)] = [
        ("/Library/LaunchDaemons", L("Mac の起動のときに動く設定")),
        ("/Library/LaunchAgents", L("ログインのときに動く設定（全員）")),
        ("Library/LaunchAgents", L("ログインのときに動く設定（あなた）")),
        ("/Library/PrivilegedHelperTools", L("管理者の権限で動く手伝い")),
        ("/Library/Extensions", L("ドライバー（カーネル拡張）")),
        ("/Library/PreferencePanes", L("システム設定のパネル")),
        ("/Library/Audio/Plug-Ins/HAL", L("音のドライバー")),
        ("/Library/Input Methods", L("入力ソース")),
    ]

    func systemParts() -> [Item] {
        struct Part { let path: String; let kind: String; let id: String }
        var parts: [Part] = []
        for (dir, kind) in Self.systemPlaces {
            let d = dir.hasPrefix("/") ? dir : home + "/" + dir
            for n in (try? FileManager.default.contentsOfDirectory(atPath: d)) ?? [] where !n.hasPrefix(".") {
                let base = ["plist", "kext", "prefPane", "driver", "app", "bundle", "plugin"]
                    .reduce(n) { $0.hasSuffix("." + $1) ? String($0.dropLast($1.count + 1)) : $0 }
                guard let id = bundleID(from: base, in: "") else { continue }
                parts.append(Part(path: d + "/" + n, kind: kind, id: id))
            }
        }
        // システム拡張（ネットワーク・ウイルス対策・VPN など）
        for (id, name) in systemExtensions() {
            parts.append(Part(path: L("システム拡張：{0}（{1}）", name, id), kind: L("システム拡張"), id: id))
        }
        let installed = installedBundleIDs()
        let byVendor = Dictionary(grouping: parts) { vendor(of: $0.id) }
        return byVendor.compactMap { co, ps in
            onProgress?(co)
            // 持ち主のアプリ：同じ製品 → 同じ会社 → 名前に会社の言葉が入ったアプリ（dev.orbstack ↔ OrbStack.app）
            let products = Set(ps.map { product(of: $0.id) })
            let word = co.split(separator: ".").last.map(String.init) ?? co
            // 削除アプリ（Uninstall…）は持ち主にしない
            func url(_ id: String) -> URL? {
                guard let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
                let n = u.lastPathComponent.lowercased()
                return n.contains("uninstall") || n.contains("アンインストール") ? nil : u
            }
            let appURL = installed.filter { products.contains(product(of: $0)) }.lazy.compactMap(url).first
                ?? installed.filter { vendor(of: $0) == co }.lazy.compactMap(url).first
                ?? appNamed(word)
            let appName = appURL.map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") }
            // 製品まで合うアプリ（か名前で見つけたアプリ）があればその名前、会社が同じだけなら会社の名前
            let exact = installed.contains { products.contains(product(of: $0)) && url($0) != nil } || (appNamed(word) != nil && appURL == appNamed(word))
            // 設定の画面・インストーラーなど、中身の分からない名前のアプリなら会社の名前に（ConfigDialog → Google）
            let vague = ["config", "dialog", "installer", "helper", "setup", "updater", "uninstall"].contains { (appName ?? "").lowercased().contains($0) }
            let who = exact && !vague ? (appName ?? vendorName(ps[0].id)) : vendorName(ps[0].id)
            let real = ps.filter { $0.path.hasPrefix("/") }
            var size: Int64 = 0
            for p in real { size += remember(p.path).size }
            let kinds = Dictionary(grouping: ps, by: \.kind).map { "\($0.key) \($0.value.count)" }.sorted().joined(separator: L("・"))
            let un = uninstaller(for: co)
            var it = Item(category: .system, name: L("{0}（{1} 個）", who, ps.count), path: real.first?.path ?? ps[0].path, size: size,
                          verdict: .keep,
                          what: L("{0} が Mac に入れた、裏で動く部品やドライバー（{1}）。", who, kinds),
                          effect: (appName != nil
                            ? L("{0} が使っている部品です。使っているなら、そのままにしておきます。使わなくなったら、", who)
                            : L("持ち主のアプリが見つかりません。アプリを消したあとの消し忘れかもしれません。消すときは、"))
                            + (un.map { L("削除アプリ「{0}」で消すのが正しい方法です。", ($0 as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "")) }
                               ?? L("メーカーの削除アプリやサイトの手順で消します（分からなければ「AI に聞く」で）。"))
                            + L("管理者のパスワードが要る場所なので、Shirabe では消しません。"),
                          appPath: appURL?.path, modified: real.compactMap { modified($0.path) }.max())
            it.extraPaths = real.dropFirst().map(\.path)
            it.leftoverTop = ps.map { TopEntry(name: $0.path.replacingOccurrences(of: home + "/", with: "~/"), size: $0.path.hasPrefix("/") ? (memo[$0.path]?.size ?? 0) : 0) }
            it.extraClues = [appName != nil
                ? Clue(kind: .good, text: exact ? L("持ち主のアプリ「{0}」は入っています", appName!) : L("同じ会社のアプリ「{0}」が入っています", appName!))
                : Clue(kind: .warn, text: L("持ち主のアプリが見つかりません（消し忘れかもしれません）"))]
            if let un { it.extraClues.append(Clue(kind: .info, text: L("削除アプリがあります：{0}", un.replacingOccurrences(of: home, with: "~")))) }
            it.ownerClue = nil
            return it
        }
    }

    /// 名前にその言葉が入ったアプリ（/Applications のすぐ下）
    func appNamed(_ word: String) -> URL? {
        guard word.count >= 4 else { return nil }
        let w = word.lowercased()
        return ((try? FileManager.default.contentsOfDirectory(atPath: "/Applications")) ?? [])
            .first { $0.hasSuffix(".app") && $0.lowercased().replacingOccurrences(of: " ", with: "").contains(w) }
            .map { URL(fileURLWithPath: "/Applications/" + $0) }
    }

    /// 動いているシステム拡張（ID と名前）
    func systemExtensions() -> [(String, String)] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/systemextensionsctl")
        p.arguments = ["list"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        // *	*	TEAMID	com.eset.endpoint (10.0/10.0)	ESET Real-time File System Protection	[activated enabled]
        return (String(data: data, encoding: .utf8) ?? "").split(separator: "\n").compactMap { line in
            let cols = line.split(separator: "\t").map { $0.trimmingCharacters(in: .whitespaces) }
            guard cols.count >= 5, line.contains("[activated") else { return nil }
            let id = cols[3].components(separatedBy: " (").first ?? cols[3]
            return (id, cols[4])
        }
    }

    /// その会社の削除アプリ（名前に Uninstall・アンインストール・削除・Remove が入ったアプリ）
    func uninstaller(for co: String) -> String? {
        let word = co.split(separator: ".").last.map(String.init)?.lowercased() ?? co
        let roots = ["/Applications", home + "/Applications", "/Library/Application Support"]
        for r in roots {
            guard let en = FileManager.default.enumerator(at: URL(fileURLWithPath: r), includingPropertiesForKeys: nil,
                                                          options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let u as URL in en {
                if en.level > 3 { en.skipDescendants(); continue }
                guard u.pathExtension == "app" else { continue }
                let n = u.path.lowercased()
                let isUn = ["uninstall", "アンインストール", "削除", "remove"].contains { n.contains($0) }
                if isUn, n.contains(word) { return u.path }
            }
        }
        return nil
    }
}
