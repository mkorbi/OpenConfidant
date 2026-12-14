import AppKit

/// Exports a meeting's summary (and optionally its transcript) as Markdown,
/// PDF or rich text (RTF opens in Word, Pages and TextEdit).
@MainActor
enum MeetingExporter {
    enum Format: String, CaseIterable, Identifiable {
        case markdown = "Markdown"
        case pdf = "PDF"
        case richText = "Rich Text (Word, Pages)"
        var id: String { rawValue }
        var fileExtension: String {
            switch self {
            case .markdown: "md"
            case .pdf: "pdf"
            case .richText: "rtf"
            }
        }
    }

    // MARK: Markdown

    static func markdown(meeting: Meeting, summary: String?, transcript: Transcript?) -> String {
        var parts = ["# \(meeting.title)", "_\(subtitle(meeting))_"]
        if let invited = invitedLine(meeting) { parts.append("_\(invited)_") }
        if let summary { parts.append(summary) }
        if let transcript, !transcript.isEmpty {
            parts.append("## Transcript")
            parts.append(transcript.timestampedText.components(separatedBy: "\n").joined(separator: "  \n"))
        }
        return parts.joined(separator: "\n\n") + "\n"
    }

    static func invitedLine(_ meeting: Meeting) -> String? {
        guard let attendees = meeting.attendees, !attendees.isEmpty else { return nil }
        return "Invited: " + attendees.joined(separator: ", ")
    }

    static func subtitle(_ meeting: Meeting) -> String {
        meeting.startedAt.formatted(date: .complete, time: .shortened) + " · " + Transcript.timestamp(meeting.duration)
    }

    // MARK: Attributed document (PDF, RTF)

    static func document(meeting: Meeting, summary: String?, transcript: Transcript?) -> NSAttributedString {
        let doc = NSMutableAttributedString()
        func add(_ text: NSAttributedString, spacingBefore: CGFloat = 0, spacingAfter: CGFloat = 4, indent: CGFloat = 0, hanging: CGFloat = 0) {
            let style = NSMutableParagraphStyle()
            style.paragraphSpacingBefore = spacingBefore
            style.paragraphSpacing = spacingAfter
            style.firstLineHeadIndent = indent
            style.headIndent = indent + hanging
            style.lineHeightMultiple = 1.15
            let line = NSMutableAttributedString(attributedString: text)
            line.append(NSAttributedString(string: "\n"))
            line.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: line.length))
            doc.append(line)
        }

        add(inline(meeting.title, size: 22, weight: .bold), spacingAfter: 2)
        add(inline(subtitle(meeting), size: 11, color: .secondaryLabelColor), spacingAfter: invitedLine(meeting) == nil ? 14 : 2)
        if let invited = invitedLine(meeting) {
            add(inline(invited, size: 11, color: .secondaryLabelColor), spacingAfter: 14)
        }

        if let summary {
            for block in MarkdownBlock.parse(summary) {
                switch block {
                case .heading(let level, let text):
                    add(inline(text, size: level <= 1 ? 17 : level == 2 ? 14 : 12, weight: .bold),
                        spacingBefore: level <= 2 ? 12 : 6)
                case .bullet(let indent, let text):
                    add(listItem("•", text), indent: CGFloat(indent) * 18, hanging: 16)
                case .task(let indent, let done, let text):
                    add(listItem(done ? "☑" : "☐", text), indent: CGFloat(indent) * 18, hanging: 16)
                case .numbered(let indent, let number, let text):
                    add(listItem("\(number).", text), indent: CGFloat(indent) * 18, hanging: 20)
                case .paragraph(let text):
                    add(inline(text), spacingAfter: 6)
                case .rule:
                    add(NSAttributedString(string: "———"), spacingBefore: 4, spacingAfter: 8)
                }
            }
        }

        if let transcript, !transcript.isEmpty {
            add(inline("Transcript", size: 14, weight: .bold), spacingBefore: 18)
            for segment in transcript.segments {
                let line = NSMutableAttributedString()
                line.append(inline(Transcript.timestamp(segment.start) + "  ", size: 10, color: .secondaryLabelColor, monospaced: true))
                if let speaker = transcript.label(for: segment) {
                    line.append(inline(speaker + ": ", size: 10, weight: .semibold))
                }
                line.append(NSAttributedString(string: segment.text, attributes: [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: NSColor.textColor]))
                add(line, spacingAfter: 2, hanging: 48)
            }
        }
        return doc
    }

    private static func listItem(_ marker: String, _ text: String) -> NSAttributedString {
        let item = NSMutableAttributedString(attributedString: inline(marker + "\t", color: .secondaryLabelColor))
        item.append(inline(text))
        return item
    }

    /// Inline Markdown → attributed text with real bold / italic / code fonts.
    static func inline(_ markdown: String, size: CGFloat = 11, weight: NSFont.Weight = .regular,
                       color: NSColor = .textColor, monospaced: Bool = false) -> NSAttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        let parsed = (try? AttributedString(markdown: markdown, options: options)) ?? AttributedString(markdown)
        let result = NSMutableAttributedString()
        for run in parsed.runs {
            let text = String(parsed[run.range].characters)
            let intent = run.inlinePresentationIntent ?? []
            var font = monospaced || intent.contains(.code)
                ? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
                : NSFont.systemFont(ofSize: size, weight: intent.contains(.stronglyEmphasized) ? .bold : weight)
            if intent.contains(.emphasized) {
                font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
            }
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
            if let link = run.link { attributes[.link] = link }
            result.append(NSAttributedString(string: text, attributes: attributes))
        }
        return result
    }

    // MARK: Writing files

    static func write(_ format: Format, meeting: Meeting, summary: String?, transcript: Transcript?, to url: URL) throws {
        switch format {
        case .markdown:
            try markdown(meeting: meeting, summary: summary, transcript: transcript)
                .write(to: url, atomically: true, encoding: .utf8)
        case .richText:
            let doc = printable(document(meeting: meeting, summary: summary, transcript: transcript))
            let data = try doc.data(from: NSRange(location: 0, length: doc.length),
                                    documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
            try data.write(to: url, options: .atomic)
        case .pdf:
            try writePDF(printable(document(meeting: meeting, summary: summary, transcript: transcript)), to: url)
        }
    }

    /// Dynamic colours (label colours follow dark mode) → fixed dark-on-white
    /// colours, so files look right on paper and in other apps.
    private static func printable(_ doc: NSAttributedString) -> NSAttributedString {
        let copy = NSMutableAttributedString(attributedString: doc)
        copy.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: copy.length)) { value, range, _ in
            let secondary = (value as? NSColor) == NSColor.secondaryLabelColor
            copy.addAttribute(.foregroundColor, value: secondary ? NSColor(white: 0.4, alpha: 1) : NSColor.black, range: range)
        }
        return copy
    }

    /// Paginated A4 PDF via the print system, without showing a print panel.
    private static func writePDF(_ doc: NSAttributedString, to url: URL) throws {
        let info = NSPrintInfo(dictionary: [.jobSavingURL: url])
        info.jobDisposition = .save
        info.paperSize = NSSize(width: 595, height: 842)
        info.topMargin = 50; info.bottomMargin = 50; info.leftMargin = 56; info.rightMargin = 56
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isVerticallyCentered = false
        info.isHorizontallyCentered = false

        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        textView.drawsBackground = false
        textView.appearance = NSAppearance(named: .aqua)
        textView.textStorage?.setAttributedString(doc)
        textView.sizeToFit()

        try? FileManager.default.removeItem(at: url)
        let operation = NSPrintOperation(view: textView, printInfo: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        guard operation.run(), FileManager.default.fileExists(atPath: url.path) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }
}
