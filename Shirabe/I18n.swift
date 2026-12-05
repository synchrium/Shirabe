//
//  I18n.swift
//  Shirabe（調べ）
//
//  Copyright (C) 2026  synchrium
//
//  言葉：日本語の文をそのまま鍵にして、英語の表（Strings.en.swift）を引く（Soroe・Hayami と同じ）。
//  数などの入る所は {0} {1}…。言語は設定で「自動（Mac に合わせる）・日本語・English」
//

import Foundation

nonisolated enum Lang: String, CaseIterable, Identifiable {
    case auto, ja, en
    var id: String { rawValue }
    var label: String {
        switch self {
        case .auto: L("自動（Mac に合わせる）")
        case .ja: "日本語"
        case .en: "English"
        }
    }

    static let key = "lang"

    /// いま使う言語（ja か en）
    static var current: String {
        let v = Lang(rawValue: UserDefaults.standard.string(forKey: key) ?? "auto") ?? .auto
        switch v {
        case .ja: return "ja"
        case .en: return "en"
        case .auto: return (Locale.preferredLanguages.first ?? "ja").hasPrefix("ja") ? "ja" : "en"
        }
    }
}

/// 日本語の文を、いまの言語にする
nonisolated func L(_ key: String, _ args: Any...) -> String {
    var s = Lang.current == "en" ? (english[key] ?? key) : key
    for (i, a) in args.enumerated() { s = s.replacingOccurrences(of: "{\(i)}", with: "\(a)") }
    return s
}

/// 日付・時刻は、Mac の言語ではなくアプリの言語で書く（英語の画面で「2026年10月22日」にならないように）
nonisolated extension Date {
    func fmt(date: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle) -> String {
        formatted(Date.FormatStyle(date: date, time: time).locale(Locale(identifier: Lang.current == "en" ? "en_US" : "ja_JP")))
    }
}
