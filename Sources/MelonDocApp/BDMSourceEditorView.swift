import AppKit
import MelonDocCore
import SwiftUI

/// AppKit NSTextView wrapper providing real-time BDM v2.0 (`@block`) & legacy v1 (`<tag>...</>`)
/// syntax highlighting adapted to the active `BDMTheme`.
struct BDMSourceEditorView: NSViewRepresentable {
    @Binding var text: String
    var theme: BDMTheme = .editorialLightGreen
    var onSave: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = theme.nsPaperBg

        let textView = NSTextView()
        textView.delegate = context.coordinator
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.isRichText = false
        textView.importsGraphics = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.usesFindBar = true
        textView.drawsBackground = true
        textView.backgroundColor = theme.nsPaperBg
        textView.insertionPointColor = theme.nsTagColor
        textView.textContainerInset = NSSize(width: 28, height: 22)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(
            width: scrollView.contentSize.width,
            height: CGFloat.greatestFiniteMagnitude
        )

        textView.string = text
        BDMSyntaxHighlighter.apply(to: textView.textStorage, theme: theme)

        scrollView.documentView = textView
        context.coordinator.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if scrollView.backgroundColor != theme.nsPaperBg {
            scrollView.backgroundColor = theme.nsPaperBg
            textView.backgroundColor = theme.nsPaperBg
            textView.insertionPointColor = theme.nsTagColor
            BDMSyntaxHighlighter.apply(to: textView.textStorage, theme: theme)
        }
        if !context.coordinator.isUpdatingFromView && textView.string != text {
            let selectedRanges = textView.selectedRanges
            textView.string = text
            BDMSyntaxHighlighter.apply(to: textView.textStorage, theme: theme)
            textView.selectedRanges = selectedRanges
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: BDMSourceEditorView
        weak var textView: NSTextView?
        var isUpdatingFromView = false
        private var debounceWorkItem: DispatchWorkItem?

        init(_ parent: BDMSourceEditorView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            isUpdatingFromView = true
            parent.text = textView.string
            BDMSyntaxHighlighter.apply(to: textView.textStorage, theme: parent.theme)
            isUpdatingFromView = false

            debounceWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                self?.parent.onSave()
            }
            debounceWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: item)
        }
    }
}

enum BDMSyntaxHighlighter {
    private static let bodyFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    private static let mediumMonoFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .medium)
    private static let semiboldMonoFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .semibold)
    private static let headingFont = NSFont.systemFont(ofSize: 15.5, weight: .bold)

    static func apply(to storage: NSTextStorage?, theme: BDMTheme = MelonTheme.active) {
        guard let storage else { return }
        let fullString = storage.string as NSString
        let fullRange = NSRange(location: 0, length: fullString.length)

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 5

        storage.beginEditing()
        storage.setAttributes([
            .font: bodyFont,
            .foregroundColor: theme.nsBodyInk,
            .paragraphStyle: paragraphStyle
        ], range: fullRange)

        var activeTag: String? = nil
        var inFence = false
        var lineStart = 0

        while lineStart < fullString.length {
            let lineRange = fullString.lineRange(for: NSRange(location: lineStart, length: 0))
            let rawLine = fullString.substring(with: lineRange)
            let line = rawLine.trimmingCharacters(in: CharacterSet.newlines)
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence.toggle()
                storage.addAttributes([
                    .foregroundColor: theme.nsMutedText,
                    .backgroundColor: theme.nsCodeBg
                ], range: lineRange)
            } else if inFence {
                storage.addAttributes([
                    .foregroundColor: theme.nsBodyInk,
                    .backgroundColor: theme.nsCodeBg
                ], range: lineRange)
            } else if let v2Header = parseV2Header(trimmed) {
                activeTag = v2Header.tag
                let kind = BDMBlockKind(tagName: v2Header.tag)
                let pill = theme.tagPillStyle(for: kind)
                // Highlight `@tag` in category Morandi tint + semibold, and inline arg in muted text
                let tagTokenLength = v2Header.tag.utf16.count + 1 // "@" + tag
                let nsRaw = rawLine as NSString
                let atPos = nsRaw.range(of: "@").location
                if atPos != NSNotFound {
                    let tagRange = NSRange(location: lineRange.location + atPos, length: min(tagTokenLength, lineRange.length - atPos))
                    storage.addAttributes([
                        .font: semiboldMonoFont,
                        .foregroundColor: pill.nsFg
                    ], range: tagRange)

                    let argStart = tagRange.location + tagRange.length
                    let argLen = NSMaxRange(lineRange) - argStart
                    if argLen > 0 {
                        storage.addAttributes([
                            .font: mediumMonoFont,
                            .foregroundColor: theme.nsMutedText
                        ], range: NSRange(location: argStart, length: argLen))
                    }
                }
            } else if trimmed == "---" || trimmed.hasPrefix("--- ") {
                storage.addAttributes([
                    .font: mediumMonoFont,
                    .foregroundColor: theme.nsMutedText,
                    .backgroundColor: theme.nsCodeBg
                ], range: lineRange)
            } else if activeTag == nil, let openedTag = parseLegacyOpenTag(trimmed) {
                activeTag = openedTag
                storage.addAttributes([
                    .font: mediumMonoFont,
                    .foregroundColor: theme.nsTagColor
                ], range: lineRange)
            } else if activeTag != nil, trimmed == "</>" {
                activeTag = nil
                storage.addAttributes([
                    .font: mediumMonoFont,
                    .foregroundColor: theme.nsTagColor
                ], range: lineRange)
            } else if let tag = activeTag {
                if tag == "discipline" || tag == "rule" {
                    storage.addAttribute(.backgroundColor, value: theme.nsCodeBg, range: lineRange)
                }
                if let colonRange = keyPrefixColonRange(in: rawLine) {
                    let keyLength = colonRange.location + colonRange.length
                    let keyNSRange = NSRange(location: lineRange.location, length: keyLength)
                    storage.addAttributes([
                        .font: mediumMonoFont,
                        .foregroundColor: theme.nsKeyColor
                    ], range: keyNSRange)
                }
            } else if trimmed.hasPrefix("#") {
                storage.addAttributes([
                    .font: headingFont,
                    .foregroundColor: theme.nsTitleInk
                ], range: lineRange)
            } else if trimmed.hasPrefix(">") {
                storage.addAttribute(.foregroundColor, value: theme.nsMutedText, range: lineRange)
            }

            lineStart = NSMaxRange(lineRange)
        }

        storage.endEditing()
    }

    private static func parseV2Header(_ trimmed: String) -> (tag: String, arg: String?)? {
        guard trimmed.hasPrefix("@"), trimmed.count >= 2 else { return nil }
        let rest = String(trimmed.dropFirst())
        let parts = rest.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
        guard let rawTag = parts.first else { return nil }
        let tag = String(rawTag).lowercased()
        guard BDMParser.isValidTagName(tag) else { return nil }
        let arg = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : nil
        return (tag, arg)
    }

    private static func parseLegacyOpenTag(_ trimmed: String) -> String? {
        guard trimmed.hasPrefix("<"), trimmed.hasSuffix(">"), trimmed.count >= 3 else { return nil }
        let inner = String(trimmed.dropFirst().dropLast())
        guard BDMParser.isValidTagName(inner) else { return nil }
        return inner
    }

    /// Matches clean `key:` lines (short key before first ASCII colon `:` or fullwidth `：` without spaces/prose)
    private static func keyPrefixColonRange(in line: String) -> NSRange? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("- "), !trimmed.hasPrefix("* "), !trimmed.hasPrefix("#") else {
            return nil
        }
        let ns = line as NSString
        let ascii = ns.range(of: ":")
        let fullWidth = ns.range(of: "：")
        let match: NSRange
        if ascii.location != NSNotFound && fullWidth.location != NSNotFound {
            match = ascii.location < fullWidth.location ? ascii : fullWidth
        } else if ascii.location != NSNotFound {
            match = ascii
        } else if fullWidth.location != NSNotFound {
            match = fullWidth
        } else {
            return nil
        }
        // Only treat as a key prefix if key is concise (<= 16 UTF-16 units) and not a prose sentence
        guard match.location > 0 && match.location <= 16 else { return nil }
        let keyPart = ns.substring(to: match.location).trimmingCharacters(in: .whitespaces)
        guard !keyPart.isEmpty, !keyPart.contains("，"), !keyPart.contains("。") else { return nil }
        let isPureASCIIKey = keyPart.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }
        if !isPureASCIIKey && keyPart.count > 6 {
            return nil
        }
        return match
    }
}
