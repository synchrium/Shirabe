//
//  ChatPanel.swift
//  Shirabe（調べ）
//
//  Copyright (C) 2026  synchrium
//
//  下の会話のパネル「AI に相談」（⌥⌘J）の見た目。中身は Chat.swift
//

import SwiftUI

struct ChatPanel: View {
    @Bindable var chat: Chat
    /// 今選んでいる項目（名前と、Shirabe が調べたこと）
    let item: (id: String, name: String, detail: String, paths: [String])?
    var close: () -> Void
    @FocusState private var focused: Bool
    @AppStorage("chatHeight") private var height = 270.0
    @State private var dragFrom: Double?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("AI").sfont(.caption2, bold: true).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Color.accentColor, in: Capsule())
                Text(L("AI に相談")).sfont(.callout, bold: true)
                if let it = item {
                    Text(L("「{0}」について", it.name)).sfont(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Button { chat.reset() } label: { Text(L("新しい会話")).sfont(.caption) }
                    .disabled(chat.busy)
                    .help(L("新しい会話（前の話を忘れる）"))
                Button { close() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help(L("閉じる（⌥⌘J）"))
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            Divider()
            if !chat.found {
                ChatSetup(chat: chat)
            } else {
            ScrollViewReader { sp in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if chat.messages.isEmpty {
                            Text(L("選んでいる項目について、この Mac の Claude Code に相談できます。\n例：「これは何？ 消しても大丈夫？」「中の一番大きいものは何？」「消すならどうするのが安全？」\nAI は見るだけで、消したり動かしたりはしません。消すときは、いつもどおりチェックしてゴミ箱へ。"))
                                .sfont(.callout).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        ForEach(chat.messages) { m in
                            ChatBubble(m: m, busy: chat.busy && m.id == chat.messages.last?.id).id(m.id)
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                }
                .onChange(of: chat.messages.last?.text) { sp.scrollTo("end", anchor: .bottom) }
                .onChange(of: chat.messages.last?.tools.count) { sp.scrollTo("end", anchor: .bottom) }
                .onChange(of: chat.messages.count) { sp.scrollTo("end", anchor: .bottom) }
            }
            Divider()
            HStack(alignment: .bottom, spacing: 8) {
                TextField(L("AI に相談する（Return で送る・⌥Return で改行）"), text: $chat.input, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(1...5)
                    .sfont(.body)
                    .focused($focused)
                    .onSubmit { send() }
                Button { chat.busy ? chat.stop() : send() } label: { Text(chat.busy ? L("止める") : L("送る")).sfont(.body, bold: true) }
                    .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            }
        }
        .frame(height: height)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .top) {
            // ドラッグで高さを変える
            Color.clear.frame(height: 8).contentShape(Rectangle()).offset(y: -4)
                .onHover { $0 ? NSCursor.resizeUpDown.push() : NSCursor.pop() }
                .gesture(DragGesture(coordinateSpace: .global)
                    .onChanged { g in
                        let h0 = dragFrom ?? height
                        if dragFrom == nil { dragFrom = h0 }
                        height = min(640, max(150, h0 - g.translation.height))
                    }
                    .onEnded { _ in dragFrom = nil })
        }
        .onAppear { if !chat.found { chat.recheck() }; focused = true }
    }

    private func send() {
        guard !chat.busy else { return }
        chat.send(item: item)
        focused = true
    }
}

private struct ChatBubble: View {
    let m: Chat.Msg
    let busy: Bool

    var body: some View {
        if m.user {
            VStack(alignment: .trailing, spacing: 4) {
                if let a = m.about {
                    Text(L("「{0}」について", a)).sfont(.caption2).foregroundStyle(.secondary)
                }
                Text(m.text).sfont(.body).textSelection(.enabled)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(Color.accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 11))
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.leading, 80)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(m.tools.enumerated()), id: \.offset) { _, t in
                    Text("・" + t).sfont(.caption).foregroundStyle(.secondary)
                }
                if !m.text.isEmpty {
                    MarkdownBlocks(text: m.text)
                } else if busy {
                    Text(L("考えています…")).sfont(.caption).foregroundStyle(.secondary)
                }
                if let e = m.error {
                    Text(e).sfont(.callout).foregroundStyle(.red).textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

}

/// 返事の Markdown：見出し（#）・箇条書き（- *）・番号（1.）・コードのかたまり（```）・引用（>）を形にし、1 行の中の太字・コード・リンクは AttributedString で
private struct MarkdownBlocks: View {
    let text: String

    enum Block { case heading(String), bullet(String, Int), number(String, String, Int), code(String), quote(String), para(String), gap }

    /// 1 行の中の飾り。太字（**…**）は自分で分ける（Markdown の決まりでは「**索引（インデックス）**です」のように、閉じる ** が記号の後ろで文字が続くと太字にならないため）
    static func inline(_ s: String) -> AttributedString {
        func md(_ t: String) -> AttributedString {
            (try? AttributedString(markdown: t, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(t)
        }
        let parts = s.components(separatedBy: "**")
        guard parts.count >= 3 else { return md(s) }
        var out = AttributedString()
        for (i, p) in parts.enumerated() {
            let bold = i % 2 == 1 && i < parts.count - 1   // 閉じていない最後の ** はそのまま
            if i % 2 == 1 && !bold { out += AttributedString("**") }
            var a = md(p)
            if bold { a.inlinePresentationIntent = (a.inlinePresentationIntent ?? []).union(.stronglyEmphasized) }
            out += a
        }
        return out
    }

    static func parse(_ text: String) -> [Block] {
        var out: [Block] = []
        var code: [String]? = nil
        for raw in text.components(separatedBy: "\n") {
            if raw.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                if let c = code { out.append(.code(c.joined(separator: "\n"))); code = nil } else { code = [] }
                continue
            }
            if code != nil { code!.append(raw); continue }
            let indent = raw.prefix { $0 == " " }.count / 2
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { if case .gap? = out.last {} else if !out.isEmpty { out.append(.gap) }; continue }
            if let r = line.range(of: #"^#{1,6}\s+"#, options: .regularExpression) { out.append(.heading(String(line[r.upperBound...]))); continue }
            if let r = line.range(of: #"^[-*•]\s+"#, options: .regularExpression) { out.append(.bullet(String(line[r.upperBound...]), indent)); continue }
            if let r = line.range(of: #"^\d+[.)]\s+"#, options: .regularExpression) {
                out.append(.number(String(line[..<r.upperBound]).trimmingCharacters(in: .whitespaces), String(line[r.upperBound...]), indent)); continue
            }
            if let r = line.range(of: #"^>\s?"#, options: .regularExpression) { out.append(.quote(String(line[r.upperBound...]))); continue }
            if line.range(of: #"^(-{3,}|\*{3,})$"#, options: .regularExpression) != nil { out.append(.gap); continue }
            out.append(.para(line))
        }
        if let c = code { out.append(.code(c.joined(separator: "\n"))) }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(Self.parse(text).enumerated()), id: \.offset) { _, b in
                switch b {
                case .heading(let t):
                    Text(Self.inline(t)).sfont(.body, bold: true).padding(.top, 4)
                case .bullet(let t, let n):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•").sfont(.body).foregroundStyle(.secondary)
                        Text(Self.inline(t)).sfont(.body)
                    }
                    .padding(.leading, CGFloat(n) * 16 + 4)
                case .number(let k, let t, let n):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(k).sfont(.body).foregroundStyle(.secondary).monospacedDigit()
                        Text(Self.inline(t)).sfont(.body)
                    }
                    .padding(.leading, CGFloat(n) * 16 + 4)
                case .code(let t):
                    Text(t).sfont(.callout, mono: true)
                        .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
                case .quote(let t):
                    Text(Self.inline(t)).sfont(.body).foregroundStyle(.secondary)
                        .padding(.leading, 8)
                        .overlay(alignment: .leading) { Rectangle().fill(.tertiary).frame(width: 3) }
                case .para(let t):
                    Text(Self.inline(t)).sfont(.body)
                case .gap:
                    Color.clear.frame(height: 4)
                }
            }
        }
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// はじめての準備：この Mac に Claude Code が見つからないときの案内
private struct ChatSetup: View {
    let chat: Chat
    @State private var copied = false
    @State private var msg = ""
    private let cmd = "curl -fsSL https://claude.ai/install.sh | bash"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("はじめての準備：Claude Code をつなぐ")).sfont(.headline)
                Text(L("この Mac の Claude Code（Anthropic の AI）と話します。API キーの入力はいりません。Claude のアカウント（Pro・Max など）でログインして使います。"))
                    .sfont(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. " + L("ターミナルを開いて、次の 1 行を貼り付けて Return（Claude Code を入れる）")).sfont(.body)
                    HStack(spacing: 8) {
                        Text(cmd).sfont(.callout, mono: true).textSelection(.enabled)
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
                        Button(copied ? L("コピーしました") : L("コピー")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(cmd, forType: .string)
                            copied = true
                        }
                    }
                    .padding(.leading, 16)
                    Text("2. " + L("ターミナルで claude と入れて Return。画面の案内に沿ってログインする")).sfont(.body)
                    Text("3. " + L("済んだら、下の［もう一度さがす］を押す")).sfont(.body)
                }
                HStack(spacing: 14) {
                    Button(L("もう一度さがす")) {
                        chat.recheck()
                        msg = chat.found ? "" : L("まだ見つかりません。インストールが終わっているか確かめてください")
                    }
                    .buttonStyle(.borderedProminent)
                    Link(L("くわしい説明（Anthropic のページ）"), destination: URL(string: "https://code.claude.com/docs/ja/setup")!).sfont(.callout)
                    if !msg.isEmpty { Text(msg).sfont(.caption).foregroundStyle(.secondary) }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
