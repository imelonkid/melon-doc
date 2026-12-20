import AppKit
import SwiftUI

/// Native AppKit multi-line chat input where `Enter` submits and `Shift+Enter` inserts a newline.
struct ChatComposerEditor: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String = "输入消息，使用 @ 引用知识库文档…"
    var theme: BDMTheme
    var onSubmit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false

        let textView = SubmitHandlingTextView()
        textView.delegate = context.coordinator
        textView.onSubmit = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onSubmit()
        }
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.isRichText = false
        textView.drawsBackground = false
        textView.font = NSFont.systemFont(ofSize: 13)
        textView.textColor = theme.nsBodyInk
        textView.insertionPointColor = theme.nsTagColor
        textView.textContainerInset = NSSize(width: 2, height: 4)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.placeholderString = placeholder
        textView.placeholderColor = theme.nsMutedText
        textView.string = text

        scrollView.documentView = textView
        context.coordinator.textView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? SubmitHandlingTextView else { return }
        textView.textColor = theme.nsBodyInk
        textView.insertionPointColor = theme.nsTagColor
        textView.placeholderColor = theme.nsMutedText
        if !context.coordinator.isUpdating && textView.string != text {
            textView.string = text
            textView.needsDisplay = true
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ChatComposerEditor
        weak var textView: SubmitHandlingTextView?
        var isUpdating = false

        init(_ parent: ChatComposerEditor) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            isUpdating = true
            parent.text = tv.string
            tv.needsDisplay = true
            isUpdating = false
        }
    }
}

final class SubmitHandlingTextView: NSTextView {
    var onSubmit: (() -> Void)?
    var placeholderString: String = ""
    var placeholderColor: NSColor = .placeholderTextColor

    override func keyDown(with event: NSEvent) {
        let isReturn = (event.keyCode == 36 || event.keyCode == 76)
        if isReturn && !event.modifierFlags.contains(.shift) && !hasMarkedText() {
            onSubmit?()
            return
        }
        super.keyDown(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        if string.isEmpty && !placeholderString.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font ?? NSFont.systemFont(ofSize: 13),
                .foregroundColor: placeholderColor
            ]
            let inset = textContainerInset
            let pad = textContainer?.lineFragmentPadding ?? 5
            let rect = NSRect(x: inset.width + pad, y: inset.height, width: bounds.width - 16, height: 22)
            (placeholderString as NSString).draw(in: rect, withAttributes: attrs)
        }
    }
}
