import AppKit
import AVFoundation
import AVKit
import MelonDocCore
import SwiftUI

// MARK: - Lightweight Local Image Cache

final class WorkspaceImageCache: @unchecked Sendable {
    static let shared = WorkspaceImageCache()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 64
    }

    func image(for url: URL) -> NSImage? {
        let key = url.path as NSString
        if let cached = cache.object(forKey: key) {
            return cached
        }
        guard let loaded = NSImage(contentsOf: url) else { return nil }
        cache.setObject(loaded, forKey: key)
        return loaded
    }
}

func resolveWorkspaceMediaURL(src: String, workspaceRootURL: URL?) -> URL? {
    let trimmed = src.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, let root = workspaceRootURL else { return nil }
    if trimmed.hasPrefix("/") || trimmed.contains("..") { return nil }
    let resolved = root.appendingPathComponent(trimmed).standardizedFileURL
    let rootPath = root.standardizedFileURL.path
    guard resolved.path.hasPrefix(rootPath), FileManager.default.fileExists(atPath: resolved.path) else {
        return nil
    }
    return resolved
}

// MARK: - <media> Block Renderer

struct BDMMediaBlockView: View {
    let item: BDMMediaItem
    let workspaceRootURL: URL?
    let onPreviewFile: (URL) -> Void

    @Environment(\.bdmTheme) private var theme

    private var fileURL: URL? {
        resolveWorkspaceMediaURL(src: item.src, workspaceRootURL: workspaceRootURL)
    }

    private var maxWidthForSetting: CGFloat? {
        switch item.width?.lowercased() {
        case "compact": return 460
        case "wide": return 740
        default: return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch item.kind {
            case .image:
                imageContent
            case .video:
                videoContent
            case .audio:
                AudioAttachmentBar(item: item, fileURL: fileURL, onPreviewFile: onPreviewFile)
            case .pdf, .file:
                fileAttachmentCard
            }

            if let caption = item.caption, !caption.isEmpty, item.kind == .image || item.kind == .video {
                Text(caption)
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.mutedText)
                    .lineSpacing(3)
            }
        }
        .frame(maxWidth: maxWidthForSetting ?? .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var imageContent: some View {
        if let url = fileURL, let nsImage = WorkspaceImageCache.shared.image(for: url) {
            Button {
                onPreviewFile(url)
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(theme.hairline, lineWidth: 1)
                        )

                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.titleInk)
                        .padding(5)
                        .background(
                            Circle()
                                .fill(theme.cardBg.opacity(0.88))
                                .overlay(Circle().stroke(theme.hairline, lineWidth: 0.75))
                        )
                        .padding(8)
                }
            }
            .buttonStyle(.plain)
            .help("点击使用 QuickLook 预览原图")
        } else {
            missingMediaPlaceholder(icon: "photo", label: item.alt ?? item.src)
        }
    }

    @ViewBuilder
    private var videoContent: some View {
        if let url = fileURL {
            VStack(alignment: .leading, spacing: 6) {
                VideoPlayer(player: AVPlayer(url: url))
                    .frame(height: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(theme.hairline, lineWidth: 1)
                    )
            }
        } else {
            missingMediaPlaceholder(icon: "film", label: item.src)
        }
    }

    private var fileAttachmentCard: some View {
        let iconName = item.kind == .pdf ? "doc.richtext" : "paperclip"
        let displayName = (item.src as NSString).lastPathComponent

        return Button {
            if let url = fileURL {
                onPreviewFile(url)
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: iconName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(theme.accentText)
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(theme.accentSoft)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(displayName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.titleInk)
                        .lineLimit(1)
                    Text(item.caption ?? item.src)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.mutedText)
                        .lineLimit(1)
                }

                Spacer()

                Text(fileURL != nil ? "QuickLook 预览" : "文件未找到")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(fileURL != nil ? theme.accentText : theme.mutedText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(fileURL != nil ? theme.accentSoft : theme.disciplineBg)
                    )
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(theme.cardBg)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(theme.hairline, lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(fileURL == nil)
    }

    private func missingMediaPlaceholder(icon: String, label: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(theme.mutedText)
            Text("资源未找到：\(label)")
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(theme.mutedText)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(theme.disciplineBg)
        )
    }
}

// MARK: - Inline Audio Attachment Bar

private struct AudioAttachmentBar: View {
    let item: BDMMediaItem
    let fileURL: URL?
    let onPreviewFile: (URL) -> Void

    @Environment(\.bdmTheme) private var theme
    @State private var player: AVAudioPlayer?
    @State private var isPlaying: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            Button {
                togglePlayback()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(theme.accent))
            }
            .buttonStyle(.plain)
            .disabled(fileURL == nil)

            VStack(alignment: .leading, spacing: 1.5) {
                Text((item.src as NSString).lastPathComponent)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.titleInk)
                    .lineLimit(1)
                if let caption = item.caption, !caption.isEmpty {
                    Text(caption)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.mutedText)
                        .lineLimit(1)
                }
            }

            Spacer()

            if let url = fileURL {
                Button("预览") { onPreviewFile(url) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.accentText)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.cardBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .stroke(theme.hairline, lineWidth: 1)
                )
        )
        .onDisappear {
            player?.stop()
            isPlaying = false
        }
    }

    private func togglePlayback() {
        guard let url = fileURL else { return }
        if isPlaying {
            player?.pause()
            isPlaying = false
        } else {
            if player == nil {
                player = try? AVAudioPlayer(contentsOf: url)
            }
            player?.play()
            isPlaying = player?.isPlaying ?? false
        }
    }
}

// MARK: - <gallery> Block Renderer

struct BDMGalleryBlockView: View {
    let spec: BDMGallerySpec
    let workspaceRootURL: URL?
    let onPreviewFile: (URL) -> Void

    @Environment(\.bdmTheme) private var theme

    var body: some View {
        let cols = max(1, min(3, spec.columns))
        let rows: [[BDMMediaItem]] = stride(from: 0, to: spec.items.count, by: cols).map { start in
            Array(spec.items[start..<min(start + cols, spec.items.count)])
        }

        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: 12) {
                    ForEach(row) { item in
                        galleryTile(item)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                    if row.count < cols {
                        ForEach(0..<(cols - row.count), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
    }

    private func galleryTile(_ item: BDMMediaItem) -> some View {
        let url = resolveWorkspaceMediaURL(src: item.src, workspaceRootURL: workspaceRootURL)
        return VStack(alignment: .leading, spacing: 5) {
            if let url, let nsImage = WorkspaceImageCache.shared.image(for: url) {
                Button {
                    onPreviewFile(url)
                } label: {
                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .stroke(theme.hairline, lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .help("点击使用 QuickLook 预览原图")
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "photo")
                        .foregroundStyle(theme.mutedText)
                    Text(item.src)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.mutedText)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(theme.disciplineBg)
                )
            }

            if let caption = item.caption, !caption.isEmpty {
                Text(caption)
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.mutedText)
                    .lineSpacing(2.5)
            }
        }
    }
}

// MARK: - <layout> Block Renderer (hero | split | columns | cards | timeline)

struct BDMLayoutBlockView: View {
    let spec: BDMLayoutSpec
    let workspaceRootURL: URL?
    let onPreviewFile: (URL) -> Void

    @Environment(\.bdmTheme) private var theme

    var body: some View {
        switch spec.type {
        case .hero:
            heroLayout
        case .split:
            splitLayout
        case .cards, .columns:
            cardsOrColumnsLayout
        case .timeline:
            timelineLayout
        case .custom:
            cardsOrColumnsLayout
        }
    }

    // MARK: Hero

    private var heroLayout: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let eyebrow = spec.eyebrow, !eyebrow.isEmpty {
                Text(eyebrow.uppercased())
                    .font(MelonTheme.eyebrowFont)
                    .tracking(1.4)
                    .foregroundStyle(theme.accentText)
            }

            if spec.title != nil || spec.accent != nil || spec.titleAfter != nil {
                heroTitleView
            }

            if let subtitle = spec.subtitle, !subtitle.isEmpty {
                Text(renderLayoutInlineMarkdown(subtitle, theme: theme))
                    .font(.system(size: 13.5))
                    .foregroundStyle(theme.secondaryText)
                    .lineSpacing(4.5)
                    .textSelection(.enabled)
            }

            if !spec.pills.isEmpty {
                HStack(spacing: 6) {
                    ForEach(spec.pills, id: \.self) { pill in
                        Text(pill)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.accentText)
                            .padding(.horizontal, 8.5)
                            .padding(.vertical, 3)
                            .background(
                                Capsule()
                                    .fill(theme.accentSoft)
                                    .overlay(Capsule().stroke(theme.accentBorder, lineWidth: 0.75))
                            )
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(theme.cardBg)
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(theme.hairline, lineWidth: 1)
                )
        )
    }

    private var heroTitleView: some View {
        var combined = AttributedString()
        if let title = spec.title, !title.isEmpty {
            var part = AttributedString(title)
            part.font = .system(size: 22, weight: .bold, design: .serif)
            part.foregroundColor = theme.titleInk
            combined.append(part)
        }
        if let accent = spec.accent, !accent.isEmpty {
            if !combined.characters.isEmpty {
                combined.append(AttributedString(" "))
            }
            var part = AttributedString(accent)
            part.font = .system(size: 23, weight: .bold, design: .serif).italic()
            part.foregroundColor = theme.accentText
            combined.append(part)
        }
        if let after = spec.titleAfter, !after.isEmpty {
            if !combined.characters.isEmpty {
                combined.append(AttributedString(" "))
            }
            var part = AttributedString(after)
            part.font = .system(size: 22, weight: .bold, design: .serif)
            part.foregroundColor = theme.titleInk
            combined.append(part)
        }
        return Text(combined)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Split (2-column side-by-side)

    private var splitLayout: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title = spec.title, !title.isEmpty {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(theme.titleInk)
            }

            HStack(alignment: .center, spacing: 18) {
                ForEach(Array(spec.sections.prefix(2).enumerated()), id: \.element.id) { _, section in
                    splitSectionCell(section)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder
    private func splitSectionCell(_ section: BDMLayoutSection) -> some View {
        if let mediaSrc = section.mediaSrc, !mediaSrc.isEmpty {
            let item = BDMMediaItem(
                id: section.id,
                src: mediaSrc,
                kind: section.mediaKind ?? BDMMediaKind.infer(from: mediaSrc),
                caption: section.mediaCaption
            )
            BDMMediaBlockView(
                item: item,
                workspaceRootURL: workspaceRootURL,
                onPreviewFile: onPreviewFile
            )
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if let badge = section.badge, !badge.isEmpty {
                    Text(badge.uppercased())
                        .font(MelonTheme.eyebrowFont)
                        .tracking(1.2)
                        .foregroundStyle(theme.accentText)
                }
                if let title = section.title, !title.isEmpty {
                    Text(title)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(theme.titleInk)
                        .textSelection(.enabled)
                }
                if let subtitle = section.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.mutedText)
                }
                if !section.body.isEmpty {
                    layoutParagraphStack(section.body, fontSize: 13.5, lineSpacing: 4.5)
                }
            }
        }
    }

    // MARK: Cards / Columns (2 or 3 column grid)

    private var cardsOrColumnsLayout: some View {
        let cols = max(1, min(3, spec.columns ?? min(3, max(1, spec.sections.count))))
        let rows: [[BDMLayoutSection]] = stride(from: 0, to: spec.sections.count, by: cols).map { start in
            Array(spec.sections[start..<min(start + cols, spec.sections.count)])
        }

        return VStack(alignment: .leading, spacing: 8) {
            if let title = spec.title, !title.isEmpty {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(theme.titleInk)
            }

            VStack(spacing: 10) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(alignment: .top, spacing: 10) {
                        ForEach(row) { section in
                            cardCell(section, elevated: spec.type == .cards)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        }
                        if row.count < cols {
                            ForEach(0..<(cols - row.count), id: \.self) { _ in
                                Color.clear.frame(maxWidth: .infinity)
                            }
                        }
                    }
                }
            }
        }
    }

    private func cardCell(_ section: BDMLayoutSection, elevated: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let badge = section.badge, !badge.isEmpty {
                Text(badge.uppercased())
                    .font(MelonTheme.eyebrowFont)
                    .tracking(1.1)
                    .foregroundStyle(theme.accentText)
            }
            if let title = section.title, !title.isEmpty {
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.titleInk)
                    .textSelection(.enabled)
            }
            if let mediaSrc = section.mediaSrc, !mediaSrc.isEmpty {
                let item = BDMMediaItem(
                    id: section.id,
                    src: mediaSrc,
                    kind: section.mediaKind ?? BDMMediaKind.infer(from: mediaSrc),
                    caption: section.mediaCaption
                )
                BDMMediaBlockView(
                    item: item,
                    workspaceRootURL: workspaceRootURL,
                    onPreviewFile: onPreviewFile
                )
            }
            if !section.body.isEmpty {
                layoutParagraphStack(section.body, fontSize: 12.5, lineSpacing: 3.5)
            }
        }
        .padding(.horizontal, elevated ? 12 : 4)
        .padding(.vertical, elevated ? 11 : 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Group {
                if elevated {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(theme.cardBg)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(theme.hairline, lineWidth: 1)
                        )
                } else {
                    Color.clear
                }
            }
        )
    }

    // MARK: Timeline

    private var timelineLayout: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title = spec.title, !title.isEmpty {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(theme.titleInk)
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(spec.sections.enumerated()), id: \.element.id) { idx, section in
                    let isLast = idx == spec.sections.count - 1
                    HStack(alignment: .top, spacing: 12) {
                        // Timeline node + vertical line
                        VStack(spacing: 0) {
                            Circle()
                                .fill(theme.accent)
                                .frame(width: 8, height: 8)
                                .padding(.top, 5)
                            if !isLast {
                                Rectangle()
                                    .fill(theme.hairline)
                                    .frame(width: 1.5)
                                    .frame(maxHeight: .infinity)
                                    .padding(.top, 3)
                            }
                        }
                        .frame(width: 12)

                        // Content
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                if let badge = section.badge, !badge.isEmpty {
                                    Text(badge)
                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(theme.accentText)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(
                                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                .fill(theme.accentSoft)
                                        )
                                }
                                if let title = section.title, !title.isEmpty {
                                    Text(title)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(theme.titleInk)
                                        .textSelection(.enabled)
                                }
                            }
                            if !section.body.isEmpty {
                                layoutParagraphStack(section.body, fontSize: 12.5, lineSpacing: 3.5)
                            }
                        }
                        .padding(.bottom, isLast ? 2 : 12)
                    }
                }
            }
        }
    }

    private func layoutParagraphStack(_ text: String, fontSize: CGFloat, lineSpacing: CGFloat) -> some View {
        let paragraphs = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, para in
                Text(renderLayoutInlineMarkdown(para, theme: theme))
                    .font(.system(size: fontSize))
                    .foregroundStyle(theme.secondaryText)
                    .lineSpacing(lineSpacing)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
        }
    }
}

private func renderLayoutInlineMarkdown(_ raw: String, theme: BDMTheme) -> AttributedString {
    var attributed: AttributedString
    if let parsed = try? AttributedString(
        markdown: raw,
        options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    ) {
        attributed = parsed
    } else {
        attributed = AttributedString(raw)
    }
    for run in attributed.runs {
        if run.inlinePresentationIntent?.contains(.code) == true {
            attributed[run.range].font = .system(size: 12, design: .monospaced)
            attributed[run.range].backgroundColor = theme.inlineCodeBg
            attributed[run.range].foregroundColor = theme.bodyInk
        }
    }
    return attributed
}
