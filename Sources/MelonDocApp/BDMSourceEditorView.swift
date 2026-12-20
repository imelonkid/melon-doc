import AppKit
import MelonDocCore
import SwiftUI

/// AppKit NSTextView wrapper providing real-time 3-color Knowledge Base BDM syntax highlighting
/// on a warm paper canvas (`#FAFAF7`).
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
        textView.textContainerInset = NSSize(width: 56, height: 32)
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
        BDMSyntaxHighlighter.apply(to: textView.textStorage)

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
            BDMSyntaxHighlighter.apply(to: textView.textStorage)
        }
        if !context.coordinator.isUpdatingFromView && textView.string != text {
            let selectedRanges = textView.selectedRanges
            textView.string = text
            BDMSyntaxHighlighter.apply(to: textView.textStorage)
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
            BDMSyntaxHighlighter.apply(to: textView.textStorage)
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
    private static let bodyFont = NSFont.monospacedSystemFont(ofSize: 13.5, weight: .regular)
    private static let mediumMonoFont = NSFont.monospacedSystemFont(ofSize: 13.5, weight: .medium)
    private static let headingFont = NSFont.systemFont(ofSize: 16, weight: .bold)

    private static let keyValueTags: Set<String> = ["meta", "specs", "io", "decision"]

    static func apply(to storage: NSTextStorage?) {
        guard let storage else { return }
        let fullString = storage.string as NSString
        let fullRange = NSRange(location: 0, length: fullString.length)

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 5.5

        storage.beginEditing()
        storage.setAttributes([
            .font: bodyFont,
            .foregroundColor: MelonTheme.nsBodyCharcoal,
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
                    .foregroundColor: MelonTheme.nsMutedText,
                    .backgroundColor: MelonTheme.nsCodeBg
                ], range: lineRange)
            } else if inFence {
                storage.addAttributes([
                    .foregroundColor: MelonTheme.nsBodyCharcoal,
                    .backgroundColor: MelonTheme.nsCodeBg
                ], range: lineRange)
            } else if activeTag == nil, let openedTag = parseOpenTag(trimmed) {
                activeTag = openedTag
                storage.addAttributes([
                    .font: mediumMonoFont,
                    .foregroundColor: MelonTheme.nsTagSage
                ], range: lineRange)
            } else if activeTag != nil, trimmed == "</>" {
                activeTag = nil
                storage.addAttributes([
                    .font: mediumMonoFont,
                    .foregroundColor: MelonTheme.nsTagSage
                ], range: lineRange)
            } else if let tag = activeTag {
                if tag == "discipline" {
                    storage.addAttribute(.backgroundColor, value: MelonTheme.nsCodeBg, range: lineRange)
                }
                if keyValueTags.contains(tag), let colonRange = firstColonRange(in: rawLine) {
                    let keyLength = colonRange.location + colonRange.length
                    let keyNSRange = NSRange(location: lineRange.location, length: keyLength)
                    storage.addAttributes([
                        .font: mediumMonoFont,
                        .foregroundColor: MelonTheme.nsKeyAmber
                    ], range: keyNSRange)
                }
            } else if trimmed.hasPrefix("#") {
                storage.addAttributes([
                    .font: headingFont,
                    .foregroundColor: MelonTheme.nsTitleInk
                ], range: lineRange)
            } else if trimmed.hasPrefix(">") {
                storage.addAttribute(.foregroundColor, value: MelonTheme.nsMutedText, range: lineRange)
            }

            lineStart = NSMaxRange(lineRange)
        }

        storage.endEditing()
    }

    private static func parseOpenTag(_ trimmed: String) -> String? {
        guard trimmed.hasPrefix("<"), trimmed.hasSuffix(">"), trimmed.count >= 3 else { return nil }
        let inner = String(trimmed.dropFirst().dropLast())
        guard BDMParser.isValidTagName(inner) else { return nil }
        return inner
    }

    private static func firstColonRange(in line: String) -> NSRange? {
        let ns = line as NSString
        let ascii = ns.range(of: ":")
        let fullWidth = ns.range(of: "：")
        if ascii.location != NSNotFound && fullWidth.location != NSNotFound {
            return ascii.location < fullWidth.location ? ascii : fullWidth
        }
        if ascii.location != NSNotFound { return ascii }
        if fullWidth.location != NSNotFound { return fullWidth }
        return nil
    }
}
