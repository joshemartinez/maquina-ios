import SwiftUI

/// The blocks of an agent's reply: what its Markdown means, drawn with native text instead of raw symbols.
enum MarkdownBlock: Hashable, Sendable {
    case heading(Int, String)
    case paragraph(String)
    /// Items with their nesting level
    case bullets([ListItem])
    case numbered([ListItem])
    case code(language: String, text: String)
    case quote(String)
    case table([[String]])
    case rule
}

struct ListItem: Hashable, Sendable {
    let level: Int
    let marker: String
    let text: String
}

enum Markdown {
    static func parse(_ source: String) -> [MarkdownBlock] {
        var blocks: [MarkdownBlock] = []
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var index = 0
        var paragraph: [String] = []

        func flushParagraph() {
            let text = paragraph.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { blocks.append(.paragraph(text)) }
            paragraph.removeAll()
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                flushParagraph()
                let fence = String(trimmed.prefix(3))
                let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var code: [String] = []
                index += 1
                while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
                    code.append(lines[index])
                    index += 1
                }
                blocks.append(.code(language: language, text: code.joined(separator: "\n")))
                index += 1
                continue
            }
            if trimmed.isEmpty {
                flushParagraph()
                index += 1
                continue
            }
            if let heading = heading(trimmed) {
                flushParagraph()
                blocks.append(heading)
                index += 1
                continue
            }
            if trimmed.count >= 3, Set(trimmed.replacingOccurrences(of: " ", with: "")).count == 1,
               ["-", "*", "_"].contains(trimmed.first.map(String.init) ?? "") {
                flushParagraph()
                blocks.append(.rule)
                index += 1
                continue
            }
            if trimmed.hasPrefix("|") {
                flushParagraph()
                var rows: [[String]] = []
                while index < lines.count, lines[index].trimmingCharacters(in: .whitespaces).hasPrefix("|") {
                    let row = lines[index].trimmingCharacters(in: .whitespaces)
                    let cells = row.trimmingCharacters(in: CharacterSet(charactersIn: "|")).components(separatedBy: "|")
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                    let separator = cells.allSatisfy { !$0.isEmpty && $0.allSatisfy { "-:".contains($0) } }
                    if !separator { rows.append(cells) }
                    index += 1
                }
                blocks.append(.table(rows))
                continue
            }
            if trimmed.hasPrefix(">") {
                flushParagraph()
                var quoted: [String] = []
                while index < lines.count, lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                    quoted.append(String(lines[index].trimmingCharacters(in: .whitespaces).dropFirst()).trimmingCharacters(in: .whitespaces))
                    index += 1
                }
                blocks.append(.quote(quoted.joined(separator: "\n")))
                continue
            }
            if listItem(line) != nil {
                flushParagraph()
                var items: [ListItem] = []
                let numbered = listItem(line)?.numbered ?? false
                while index < lines.count {
                    let current = lines[index]
                    if let item = listItem(current), item.numbered == numbered || item.item.level > 0 {
                        items.append(item.item)
                    } else if !current.trimmingCharacters(in: .whitespaces).isEmpty, current.hasPrefix("  ") || current.hasPrefix("\t"),
                              let last = items.popLast() {
                        // a wrapped line of the previous item
                        items.append(ListItem(level: last.level, marker: last.marker, text: last.text + " " + current.trimmingCharacters(in: .whitespaces)))
                    } else {
                        break
                    }
                    index += 1
                }
                blocks.append(numbered ? .numbered(items) : .bullets(items))
                continue
            }
            paragraph.append(line)
            index += 1
        }
        flushParagraph()
        return blocks
    }

    private static func heading(_ line: String) -> MarkdownBlock? {
        let hashes = line.prefix { $0 == "#" }.count
        guard (1...6).contains(hashes), line.dropFirst(hashes).first == " " else { return nil }
        return .heading(hashes, String(line.dropFirst(hashes + 1)).trimmingCharacters(in: .whitespaces))
    }

    private static func listItem(_ line: String) -> (item: ListItem, numbered: Bool)? {
        let indent = line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
        let rest = line.drop { $0 == " " || $0 == "\t" }
        let level = min(3, indent / 2)
        if let first = rest.first, "-*+".contains(first), rest.dropFirst().first == " " {
            return (ListItem(level: level, marker: "•", text: String(rest.dropFirst(2))), false)
        }
        let digits = rest.prefix { $0.isNumber }
        if !digits.isEmpty, digits.count < 4 {
            let after = rest.dropFirst(digits.count)
            if let mark = after.first, mark == "." || mark == ")", after.dropFirst().first == " " {
                return (ListItem(level: level, marker: "\(digits).", text: String(after.dropFirst(2))), true)
            }
        }
        return nil
    }

    /// Bold, italics, inline code and links of one line, as attributed text.
    static func inline(_ text: String, strong: Font? = .ui(.body, .heavy)) -> AttributedString {
        var options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        options.failurePolicy = .returnPartiallyParsedIfPossible
        guard var attributed = try? AttributedString(markdown: text, options: options) else { return AttributedString(text) }
        for run in attributed.runs where run.link != nil {
            attributed[run.range].underlineStyle = .single
            attributed[run.range].foregroundColor = Theme.text
        }
        for run in attributed.runs {
            // the app's fonts have no bold face of their own for iOS to pick
            if let strong, run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true { attributed[run.range].font = strong }
            if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                attributed[run.range].backgroundColor = Theme.raised
                attributed[run.range].foregroundColor = Theme.accent
            }
        }
        return attributed
    }
}

/// An agent's reply drawn from its Markdown.
struct MarkdownView: View {
    let blocks: [MarkdownBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case let .heading(level, text):
            Text(Markdown.inline(text, strong: nil))
                .font(level <= 1 ? .ui(.title2, .strong) : level == 2 ? .ui(.title3, .strong) : .ui(.headline))
                .padding(.top, 4)
        case let .paragraph(text):
            Text(Markdown.inline(text)).font(ChatStyle.body).lineSpacing(4)
        case let .bullets(items), let .numbered(items):
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(item.marker)
                            .font(item.marker == "•" ? ChatStyle.body.weight(.bold) : ChatStyle.body.monospacedDigit())
                            .foregroundStyle(Theme.muted)
                        Text(Markdown.inline(item.text)).font(ChatStyle.body).lineSpacing(4)
                    }
                    .padding(.leading, CGFloat(item.level) * 18 + 4)
                }
            }
        case let .code(language, text):
            CodeBlock(language: language, text: text)
        case let .quote(text):
            HStack(spacing: 10) {
                Rectangle().fill(Theme.accent.opacity(0.6)).frame(width: 2)
                Text(Markdown.inline(text)).font(ChatStyle.body).foregroundStyle(Theme.muted)
            }
        case let .table(rows):
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 8) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                Text(Markdown.inline(cell, strong: .ui(.subheadline, .heavy)))
                                    .font(index == 0 ? .ui(.subheadline, .strong) : .ui(.subheadline))
                                    .frame(maxWidth: 260, alignment: .leading)
                            }
                        }
                        if index == 0 { Divider().gridCellUnsizedAxes(.horizontal) }
                    }
                }
                .padding(12)
            }
            .panel(10, fill: Theme.background)
        case .rule:
            Divider()
        }
    }
}

struct CodeBlock: View {
    let language: String
    let text: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language.isEmpty ? "código" : language).font(.ui(.caption, .medium)).foregroundStyle(Theme.muted)
                Spacer()
                Button {
                    UIPasteboard.general.string = text
                    copied = true
                } label: {
                    Icon(copied ? "checkmark" : "doc.on.doc").font(.ui(.caption))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.muted)
                .accessibilityLabel("Copiar código")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text)
                    .font(.ui(.footnote, mono: true))
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
            }
        }
        .panel(10, fill: Theme.background)
    }
}

enum ChatStyle {
    static var body: Font { .ui(.body) }
}
