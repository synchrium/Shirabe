//
//  Forgotten.swift
//  Shirabe（調べ）
//
//  Copyright (C) 2026  synchrium
//
//  大きくて忘れがちなもの：仮想マシン・iPhone のバックアップと更新ファイル・macOS のインストーラー。
//  どれも「消してよい」とは言い切れないので、初めはチェックしない（見つけて、何かを説明するのが役目）
//

import AppKit
import Foundation

nonisolated extension Scanner {
    func forgotten() -> [Item] {
        var out: [Item] = []
        out += virtualMachines()
        out += iPhoneBackups()
        out += softwareUpdates()
        out += macInstallers()
        return out
    }

    // MARK: - 仮想マシン

    /// 仮想マシンを置くアプリ：場所・中のファイルの拡張子（nil はフォルダーそのもの）・アプリの名前・バンドル ID
    static let vmPlaces: [(String, String?, String, String)] = [
        ("Virtual Machines.localized", "vmwarevm", "VMware Fusion", "com.vmware.fusion"),
        ("Virtual Machines", "vmwarevm", "VMware Fusion", "com.vmware.fusion"),
        ("Parallels", "pvm", "Parallels Desktop", "com.parallels.desktop.console"),
        ("Library/Containers/com.utmapp.UTM/Data/Documents", "utm", "UTM", "com.utmapp.UTM"),
        ("Library/Group Containers/HUAQ24HBR6.dev.orbstack/data", nil, "OrbStack", "dev.kdrag0n.MacVirt"),
        ("Library/Containers/com.docker.docker/Data/vms", nil, "Docker Desktop", "com.docker.docker"),
    ]

    func virtualMachines() -> [Item] {
        var out: [Item] = []
        for (rel, ext, app, bundle) in Self.vmPlaces {
            let dir = home + "/" + rel
            guard FileManager.default.fileExists(atPath: dir) else { continue }
            let paths = ext.map { e in children(dir).filter { $0.hasSuffix("." + e) } } ?? [dir]
            let appPath = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle)?.path
            let busy = inUse(bundle, running) || inUse(app, running)
            for p in paths {
                onProgress?((p as NSString).lastPathComponent)
                let vmName = ext == nil ? app : ((p as NSString).lastPathComponent as NSString).deletingPathExtension
                let os = guestOS(p)
                var it = Item(category: .forgotten, name: ext == nil ? L("{0} のディスク", app) : L("{0}（{1}）", vmName, app),
                              path: p, size: sizeOf(p), verdict: busy ? .keep : .think,
                              what: L("{0} の仮想マシン", app) + (ext == nil ? L("（Linux のマシンやコンテナーのデータ）。") : L("「{0}」{1}。", vmName, os.map { L("（中は {0}）", $0) } ?? ""))
                                + L("Mac の中に、もう 1 台のパソコンが入っているようなものです。"),
                              effect: (busy ? L("いま {0} が動いているので消しません。", app) : "")
                                + L("中の OS・入れたアプリ・ファイルが全部入っています。使っていなければ、{0} の中から消すのが安全です（Finder で消すと、{1} の一覧に残ることがあります）。{2} ごと消すなら Mimoto で。", app, app, app),
                              appPath: appPath, modified: nil)
                it.ownerClue = appPath == nil ? L("{0} はもう入っていません（アプリを消したあとに残った仮想マシンかもしれません）", app) : L("{0} で使うものです", app)
                out.append(it)
            }
        }
        return out
    }

    /// VMware の .vmx から中の OS（guestOS）を読む
    func guestOS(_ vm: String) -> String? {
        guard let vmx = children(vm).first(where: { $0.hasSuffix(".vmx") }),
              let text = try? String(contentsOfFile: vmx, encoding: .utf8),
              let line = text.split(separator: "\n").first(where: { $0.hasPrefix("guestOS") }) else { return nil }
        let v = line.split(separator: "=").last?.trimmingCharacters(in: CharacterSet(charactersIn: " \"")) ?? ""
        if v.contains("windows") { return v.contains("11") ? "Windows 11" : "Windows" }
        if v.contains("darwin") { return "macOS" }
        if v.contains("ubuntu") { return "Ubuntu" }
        return v.isEmpty ? nil : v
    }

    // MARK: - iPhone

    func iPhoneBackups() -> [Item] {
        let dir = home + "/Library/Application Support/MobileSync/Backup"
        return children(dir).map { p in
            onProgress?(L("iPhone のバックアップ"))
            let info = NSDictionary(contentsOfFile: p + "/Info.plist")
            let device = info?["Device Name"] as? String ?? L("iPhone・iPad")
            let date = info?["Last Backup Date"] as? Date
            let when = date.map { L("最後のバックアップは {0}", $0.fmt(date: .abbreviated, time: .omitted)) } ?? ""
            return Item(category: .forgotten, name: L("{0} のバックアップ", device), path: p, size: sizeOf(p), verdict: .think,
                        what: L("Mac に取った {0} のバックアップ。{1}。", device, when),
                        effect: L("新しい iPhone に移すときや、壊れたときに戻すためのものです。今の iPhone を iCloud にバックアップしているなら、要らないことが多いです。消すときは Finder で iPhone を選んで「バックアップを管理」からが安全です。"),
                        appPath: nil, modified: date)
        }
    }

    func softwareUpdates() -> [Item] {
        ["iPhone Software Updates", "iPad Software Updates", "iPod Software Updates"].compactMap { name in
            let p = home + "/Library/iTunes/" + name
            guard FileManager.default.fileExists(atPath: p) else { return nil }
            onProgress?(name)
            return Item(category: .forgotten, name: L("{0} の更新ファイル", name.components(separatedBy: " ").first ?? ""), path: p, size: sizeOf(p),
                        verdict: .safe, what: L("Mac から iPhone・iPad を更新したときに、ダウンロードした iOS の入れ物（.ipsw）。"),
                        effect: L("更新が終わったあとは要りません。次に Mac から更新するときに、新しいものをダウンロードし直します。"),
                        appPath: nil, modified: modified(p))
        }
    }

    func macInstallers() -> [Item] {
        ((try? FileManager.default.contentsOfDirectory(atPath: "/Applications")) ?? [])
            .filter { $0.hasPrefix("Install macOS") || $0.hasPrefix("macOS") && $0.contains("インストール") }
            .map { name in
                let p = "/Applications/" + name
                onProgress?(name)
                return Item(category: .forgotten, name: name.replacingOccurrences(of: ".app", with: ""), path: p, size: sizeOf(p),
                            verdict: .think, what: L("macOS を入れ直すための入れ物（ふつう 10 GB 以上）。"),
                            effect: L("macOS の更新や入れ直しが終わったあとは、ふつう要りません。USB のインストーラーを作る予定があるなら残しておきます。"),
                            appPath: p, modified: modified(p))
            }
    }
}
