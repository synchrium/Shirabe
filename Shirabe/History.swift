//
//  History.swift
//  Shirabe（調べ）
//
//  Copyright (C) 2026  synchrium
//
//  履歴：いつ・何を・どこからゴミ箱に入れたか（ゴミ箱の中のどこに入ったかも）を Mac に残す。
//  あとから「元に戻す」で、元の場所へ戻せる。何をしたかを言う、だんまりにしない（Soroe と同じ考え方）
//

import AppKit
import SwiftUI

/// 履歴の 1 行
struct LogEntry: Codable, Identifiable, Hashable {
    enum Action: String, Codable { case trashed, skipped, failed, restored }
    var id = UUID()
    var date: Date
    var action: Action
    var name: String
    var category: String
    var size: Int64
    /// 元の場所
    var paths: [String]
    /// ゴミ箱の中の場所（paths と同じ順。入れられなかったものは空）
    var trashed: [String] = []
    var note: String = ""
}

/// 履歴の保存（~/Library/Application Support/Shirabe/history.json）
@Observable
final class HistoryStore {
    static let shared = HistoryStore()
    private(set) var entries: [LogEntry] = []
    private let url: URL

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Shirabe")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent("history.json")
        // 見本モードでは本物の履歴を読まない・書かない（その場かぎり）
        if !Demo.on, let d = try? Data(contentsOf: url) {
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            entries = (try? dec.decode([LogEntry].self, from: d)) ?? []
        }
    }

    func add(_ e: [LogEntry]) {
        entries.append(contentsOf: e)
        save()
    }

    func replace(_ e: LogEntry) {
        if let i = entries.firstIndex(where: { $0.id == e.id }) { entries[i] = e; save() }
    }

    private func save() {
        guard !Demo.on else { return }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted]
        try? enc.encode(entries).write(to: url, options: .atomic)
    }

    var fileURL: URL { url }

    /// ゴミ箱から元の場所へ戻す。元の場所に同じ名前があれば戻さない。戻せたら履歴にも残す
    func restore(_ e: LogEntry) -> String {
        var done = 0, problems: [String] = []
        if Demo.on { done = Demo.restore(e); Demo.onRestore?() }
        for (i, src) in e.trashed.enumerated() where !Demo.on && !src.isEmpty && i < e.paths.count {
            let dst = e.paths[i]
            if FileManager.default.fileExists(atPath: dst) { problems.append(L("元の場所に同じ名前のものがあります：{0}", short(dst))); continue }
            guard FileManager.default.fileExists(atPath: src) else { problems.append(L("ゴミ箱にありません（空にしたかもしれません）：{0}", (src as NSString).lastPathComponent)); continue }
            do {
                try FileManager.default.createDirectory(atPath: (dst as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                try FileManager.default.moveItem(atPath: src, toPath: dst)
                done += 1
            } catch { problems.append(error.localizedDescription) }
        }
        if done > 0 {
            var r = e
            r.id = UUID(); r.date = Date(); r.action = .restored
            r.note = L("{0} か所を元の場所に戻しました", done)
            add([r])
        }
        return problems.isEmpty ? L("元の場所に戻しました") : problems.joined(separator: "\n")
    }
}

/// ゴミ箱の中にまだあるか（見本モードでは見せかけのゴミ箱を見る）
func inTrashNow(_ p: String) -> Bool { Demo.on ? Demo.inTrash(p) : FileManager.default.fileExists(atPath: p) }

func short(_ p: String) -> String { p.replacingOccurrences(of: NSHomeDirectory(), with: "~") }

// MARK: - 履歴の窓

struct HistoryView: View {
    @State private var store = HistoryStore.shared
    @State private var selected: LogEntry.ID?
    @State private var message = ""
    @AppStorage(Pref.scale) private var scale = TextSize.standard.rawValue

    var body: some View {
        Group {
            if store.entries.isEmpty {
                // まだ何もしていないとき：窓のまん中に 1 つだけ
                VStack(spacing: 14) {
                    Image(systemName: "clock.arrow.circlepath").font(.system(size: 44)).foregroundStyle(.secondary)
                    Text(L("まだ何もしていません。ゴミ箱に入れると、ここに残ります")).sfont(.title3, bold: true)
                    Text(L("何を・いつ・どこからゴミ箱に入れたかを残します。あとから「元に戻す」で、元の場所へ戻せます。"))
                        .sfont(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .frame(maxWidth: 460)
                }
                .padding(40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 0) {
                    List(selection: $selected) {
                        ForEach(groups, id: \.0) { day, list in
                            Section {
                                ForEach(list) { e in row(e).tag(e.id) }
                            } header: { Text(day).sfont(.caption, bold: true) }
                        }
                    }
                    .listStyle(.inset)
                    .frame(minWidth: 420)
                    Divider()
                    detail.frame(width: 380 * scale)
                }
            }
        }
        .sfont(.body)
        .frame(minWidth: 820, minHeight: 480)
    }

    var groups: [(String, [LogEntry])] {
        let sorted = store.entries.sorted { $0.date > $1.date }
        let byDay = Dictionary(grouping: sorted) { $0.date.fmt(date: .complete, time: .omitted) }
        return byDay.sorted { ($0.value.first?.date ?? .distantPast) > ($1.value.first?.date ?? .distantPast) }.map { ($0.key, $0.value) }
    }

    func label(_ a: LogEntry.Action) -> (String, Color) {
        switch a {
        case .trashed: (L("ゴミ箱へ"), .green)
        case .skipped: (L("飛ばした"), .orange)
        case .failed: (L("できなかった"), .red)
        case .restored: (L("元に戻した"), .blue)
        }
    }

    func row(_ e: LogEntry) -> some View {
        let (t, c) = label(e.action)
        return HStack(spacing: 10) {
            Text(e.date.fmt(date: .omitted, time: .shortened)).sfont(.caption).foregroundStyle(.secondary).monospacedDigit()
            Text(t).sfont(.caption, bold: true).foregroundStyle(c).frame(width: 90 * scale, alignment: .leading)
            Text(e.name).sfont(.body).lineLimit(1)
            Spacer()
            Text(sizeText(e.size)).sfont(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    @ViewBuilder var detail: some View {
        if let id = selected, let e = store.entries.first(where: { $0.id == id }) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(e.name).sfont(.title3, bold: true)
                    Text("\(label(e.action).0) · \(e.date.fmt(date: .abbreviated, time: .standard)) · \(sizeText(e.size))")
                        .sfont(.callout).foregroundStyle(.secondary)
                    if !e.note.isEmpty { Text(e.note).sfont(.callout) }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("元の場所")).sfont(.caption, bold: true).foregroundStyle(.secondary)
                        ForEach(e.paths, id: \.self) { Text(short($0)).sfont(.callout, mono: true).textSelection(.enabled) }
                    }
                    if e.action == .trashed {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L("ゴミ箱の中")).sfont(.caption, bold: true).foregroundStyle(.secondary)
                            ForEach(e.trashed.filter { !$0.isEmpty }, id: \.self) { p in
                                HStack {
                                    Text(short(p)).sfont(.callout, mono: true).textSelection(.enabled)
                                    if !inTrashNow(p) { Text(L("（もうありません）")).sfont(.caption).foregroundStyle(.secondary) }
                                }
                            }
                        }
                        HStack {
                            Button { message = store.restore(e) } label: { Label(L("元に戻す"), systemImage: "arrow.uturn.backward").sfont(.body) }
                                .disabled(!e.trashed.contains { !$0.isEmpty && inTrashNow($0) })
                            Button {
                                let urls = e.trashed.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) }
                                if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
                            } label: { Text(L("ゴミ箱の中を見る")).sfont(.body) }
                        }
                        Text(L("元に戻すと、ゴミ箱から元の場所へ動かします。ゴミ箱を空にしたあとは戻せません。")).sfont(.caption).foregroundStyle(.secondary)
                    }
                    if !message.isEmpty { Text(message).sfont(.callout).foregroundStyle(.blue) }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(spacing: 12) {
                Text(L("左から選ぶと、元の場所とゴミ箱の中の場所が出ます")).sfont(.body).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button { NSWorkspace.shared.activateFileViewerSelecting([store.fileURL]) } label: { Text(L("履歴のファイルを Finder で見る")).sfont(.callout) }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .focusEffectDisabled()
        }
    }
}
