import SwiftUI

/// Renders the Markdown that summaries use: headings, bullets, task lists,
/// numbered lists, paragraphs and inline styling. (SwiftUI's own Markdown
/// support is inline-only.)
struct MarkdownView: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private typealias Block = MarkdownBlock

    private var blocks: [Block] { MarkdownBlock.parse(markdown) }

    @ViewBuilder
    private func view(for block: Block) -> some View {
        switch block {
        case .heading(let level, let text):
            inline(text)
                .font(level == 1 ? .title2.bold() : level == 2 ? .headline : .subheadline.bold())
                .padding(.top, level <= 2 ? 10 : 4)
        case .bullet(let indent, let text):
            row(indent: indent, marker: Text("•").foregroundStyle(.secondary), text: text)
        case .task(let indent, let done, let text):
            row(indent: indent,
                marker: Image(systemName: done ? "checkmark.square" : "square").foregroundStyle(.secondary),
                text: text)
        case .numbered(let indent, let number, let text):
            row(indent: indent, marker: Text("\(number).").foregroundStyle(.secondary).monospacedDigit(), text: text)
        case .paragraph(let text):
            inline(text)
        case .rule:
            Divider().padding(.vertical, 4)
        }
    }

    private func row(indent: Int, marker: some View, text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            marker.frame(minWidth: 14, alignment: .trailing)
            inline(text)
        }
        .padding(.leading, CGFloat(indent) * 18)
    }

    private func inline(_ text: String) -> Text {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if let attributed = try? AttributedString(markdown: text, options: options) {
            return Text(attributed)
        }
        return Text(text)
    }
}

/// The block structure of the Markdown summaries use, shared by the view
/// and the PDF / rich-text export.
enum MarkdownBlock {
    case heading(level: Int, text: String)
    case bullet(indent: Int, text: String)
    case task(indent: Int, done: Bool, text: String)
    case numbered(indent: Int, number: String, text: String)
    case paragraph(String)
    case rule

    static func parse(_ markdown: String) -> [MarkdownBlock] {
        markdown.components(separatedBy: "\n").compactMap { raw in
            let indent = raw.prefix { $0 == " " || $0 == "\t" }.count / 2
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { return nil }
            if line == "---" || line == "***" { return .rule }
            if let match = line.firstMatch(of: #/^(#{1,6})\s+(.*)$/#) {
                return .heading(level: match.1.count, text: String(match.2))
            }
            if let match = line.firstMatch(of: #/^[-*+]\s+\[([ xX])\]\s+(.*)$/#) {
                return .task(indent: indent, done: match.1 != " ", text: String(match.2))
            }
            if let match = line.firstMatch(of: #/^[-*+]\s+(.*)$/#) {
                return .bullet(indent: indent, text: String(match.1))
            }
            if let match = line.firstMatch(of: #/^(\d+)[.)]\s+(.*)$/#) {
                return .numbered(indent: indent, number: String(match.1), text: String(match.2))
            }
            return .paragraph(line)
        }
    }

    /// Open task-list items (`- [ ] …`), e.g. a summary's action items.
    static func openTasks(in markdown: String) -> [String] {
        parse(markdown).compactMap {
            if case .task(_, false, let text) = $0 { return text }
            return nil
        }
    }

    /// Inline Markdown (`**bold**`, `_italic_`, `` `code` ``) as plain text.
    static func plainText(_ inline: String) -> String {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard let attributed = try? AttributedString(markdown: inline, options: options) else { return inline }
        return String(attributed.characters)
    }
}
