//
//  Settings.swift
//  Shirabe（調べ）
//
//  Copyright (C) 2026  synchrium
//
//  設定（⌘,）：外観（Mac に合わせる・ライト・ダーク）・フォント・文字の大きさ。
//  画面の文字は .sfont(…) で描き、ここで選んだフォントと倍率をかける（macOS では Dynamic Type が効かないため）
//

import AppKit
import SwiftUI

enum Pref {
    static let theme = "theme"
    static let font = "fontFamily"
    static let scale = "textScale"
}

/// 外観
enum Theme: String, CaseIterable, Identifiable {
    case auto, light, dark
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: L("Mac に合わせる")
        case .light: L("ライト")
        case .dark: L("ダーク")
        }
    }

    /// アプリ全体に当てる（窓を出す前にも呼ぶ）
    func apply() {
        NSApp?.appearance = switch self {
        case .auto: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// フォント
enum FontFamily: String, CaseIterable, Identifiable {
    case system, kakugo, maru, mincho
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: L("標準（システム）")
        case .kakugo: L("ヒラギノ角ゴ")
        case .maru: L("ヒラギノ丸ゴ")
        case .mincho: L("ヒラギノ明朝")
        }
    }

    func font(size: CGFloat, bold: Bool, mono: Bool) -> Font {
        if mono { return .system(size: size, weight: bold ? .semibold : .regular, design: .monospaced) }
        switch self {
        case .system: return .system(size: size, weight: bold ? .semibold : .regular)
        case .kakugo: return .custom(bold ? "HiraginoSans-W6" : "HiraginoSans-W3", size: size)
        case .maru: return .custom("HiraMaruProN-W4", size: size).weight(bold ? .bold : .regular)
        case .mincho: return .custom(bold ? "HiraMinProN-W6" : "HiraMinProN-W3", size: size)
        }
    }
}

/// 文字の大きさ（倍率）。初めは「中」
enum TextSize: Double, CaseIterable, Identifiable {
    case small = 1.0, medium = 1.15, large = 1.3, xlarge = 1.5
    var id: Double { rawValue }
    var label: String {
        switch self {
        case .small: L("小")
        case .medium: L("中")
        case .large: L("大")
        case .xlarge: L("特大")
        }
    }

    static let standard = TextSize.medium

    static func nearest(_ v: Double) -> TextSize {
        allCases.min { abs($0.rawValue - v) < abs($1.rawValue - v) } ?? standard
    }

    /// ⌘+ ⌘−：1 段ずつ
    static func step(_ v: Double, _ d: Int) -> Double {
        let all = allCases
        let i = all.firstIndex(of: nearest(v)) ?? 1
        return all[max(0, min(all.count - 1, i + d))].rawValue
    }
}

/// 文字の種類ごとの元の大きさ（Mac の標準に近い値）
enum TStyle {
    case big, title2, title3, headline, body, callout, caption, caption2

    var size: CGFloat {
        switch self {
        case .big: 28
        case .title2: 20
        case .title3: 15
        case .headline: 13
        case .body: 13
        case .callout: 12
        case .caption: 11
        case .caption2: 10
        }
    }
}

struct SFont: ViewModifier {
    @AppStorage(Pref.scale) private var scale = TextSize.standard.rawValue
    @AppStorage(Pref.font) private var family = FontFamily.system.rawValue
    let style: TStyle
    let bold: Bool
    let mono: Bool

    func body(content: Content) -> some View {
        content.font((FontFamily(rawValue: family) ?? .system)
            .font(size: style.size * scale, bold: bold || style == .headline, mono: mono))
    }
}

extension View {
    /// 設定のフォント・倍率で描く
    func sfont(_ style: TStyle, bold: Bool = false, mono: Bool = false) -> some View {
        modifier(SFont(style: style, bold: bold, mono: mono))
    }
}

struct SettingsView: View {
    @AppStorage(Pref.theme) private var theme = Theme.auto.rawValue
    @AppStorage(Pref.font) private var family = FontFamily.system.rawValue
    @AppStorage(Pref.scale) private var scale = TextSize.standard.rawValue

    @AppStorage(Lang.key) private var lang = Lang.auto.rawValue
    @State private var langAtOpen = Lang.current

    var body: some View {
        Form {
            Section(L("言語")) {
                Picker(L("言語"), selection: $lang) {
                    ForEach(Lang.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if Lang.current != langAtOpen {
                    Text(L("次に Shirabe を開いたときから変わります")).sfont(.caption).foregroundStyle(.orange)
                }
            }
            Section(L("外観")) {
                Picker(L("外観"), selection: $theme) {
                    ForEach(Theme.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            Section(L("文字")) {
                Picker(L("フォント"), selection: $family) {
                    ForEach(FontFamily.allCases) { f in
                        Text(f.label).font(f.font(size: 13, bold: false, mono: false)).tag(f.rawValue)
                    }
                }
                Picker(L("大きさ"), selection: Binding(get: { TextSize.nearest(scale) }, set: { scale = $0.rawValue })) {
                    ForEach(TextSize.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(L("⌘+ ⌘− ⌘0 でも変えられます")).sfont(.caption).foregroundStyle(.secondary)
            }
            Section(L("見本")) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("アプリのキャッシュ")).sfont(.title2, bold: true)
                    HStack {
                        Text(L("Google（Chrome など）")).sfont(.body)
                        Spacer()
                        Text(L("消してよい")).sfont(.caption, bold: true).foregroundStyle(.green)
                            .padding(.horizontal, 8).padding(.vertical, 2)
                            .background(.green.opacity(0.15), in: Capsule())
                        Text("1.41 GB").sfont(.body).monospacedDigit()
                    }
                    Text(L("消しても次に開くときに作り直されます。ログインやブックマークは消えません。")).sfont(.callout).foregroundStyle(.secondary)
                    Text("~/Library/Caches/Google").sfont(.callout, mono: true)
                }
                .padding(.vertical, 4)
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
        .sfont(.body)
        .onChange(of: theme) { _, v in (Theme(rawValue: v) ?? .auto).apply() }
    }
}
