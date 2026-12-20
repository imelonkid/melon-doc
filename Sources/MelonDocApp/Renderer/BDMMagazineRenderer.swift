import AppKit
import MelonDocCore
import SwiftUI

/// Universal single-page Print / Magazine editorial renderer for the `杂志刊物` (`BDMThemeID.editorialMagazine`) theme.
/// Renders ANY pure BDM + Markdown document as one continuous warm-ivory magazine page on a calm desk backdrop,
/// with zero hardcoded document assumptions and full pale-pink hover diff review support.
struct BDMMagazineDocumentView: View {
    let doc: BDMDocument
    let entries: [BlockDiffEntry]
    let workspaceRootURL: URL?
    let onPreviewFile: (URL) -> Void
    let onAccept: (String) -> Void
    let onRevert: (String) -> Void

    @Environment(\.bdmTheme) private var theme

    private var hasHeroBlock: Bool {
        entries.contains { entry in
            entry.kind == .layout && (entry.currentBlock ?? entry.baselineBlock)?.layout?.type == .hero
        }
    }

    var body: some View {
        let metaEntry = entries.first(where: { $0.kind == .meta })
        let bodyEntries = entries.filter { $0.kind != .meta }

        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 0) {
                // Running Header
                VStack(spacing: 7) {
                    Text(doc.title)
                        .font(songtiFont(size: 10.5))
                        .foregroundStyle(theme.mutedText)
                        .lineLimit(1)
                    Rectangle()
                        .fill(Color(hex: 0x9C9A94).opacity(0.55))
                        .frame(height: 0.75)
                }
                .padding(.bottom, 22)

                // If document has no `<layout type: hero>`, render a clean editorial Songti header + `<meta>` strip
                if !hasHeroBlock {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(doc.title)
                            .font(songtiFont(size: 26, weight: .semibold))
                            .foregroundStyle(theme.titleInk)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)

                        if let metaEntry, let metaBlock = metaEntry.currentBlock ?? metaEntry.baselineBlock {
                            MagazineDiffWrapper(entry: metaEntry, onAccept: onAccept, onRevert: onRevert) {
                                magazineMetaStrip(block: metaBlock)
                            }
                        }
                    }
                    .padding(.bottom, 16)

                    Rectangle()
                        .fill(theme.hairline)
                        .frame(height: 0.8)
                        .padding(.bottom, 16)
                }

                // Universal single-page vertical flow rendering EVERY BDM & Markdown block genuinely
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(bodyEntries.enumerated()), id: \.element.id) { idx, entry in
                        let prev = idx > 0 ? bodyEntries[idx - 1] : nil
                        let needsHairline = idx > 0 && !entry.hasChanges && !(prev?.hasChanges ?? false)
                        if needsHairline {
                            Rectangle()
                                .fill(theme.hairline)
                                .frame(height: 0.8)
                                .padding(.vertical, 16)
                        } else if idx > 0 {
                            Spacer().frame(height: 12)
                        }

                        MagazineDiffWrapper(entry: entry, onAccept: onAccept, onRevert: onRevert) {
                            renderBlock(entry: entry)
                        }
                    }
                }
            }
            .padding(.horizontal, 40)
            .padding(.top, 24)
            .padding(.bottom, 44)
            .frame(maxWidth: 820, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(theme.cardBg)
                    .shadow(color: Color.black.opacity(0.075), radius: 10, y: 3)
            )
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(theme.paperBg)
    }

    // MARK: - Universal Block Dispatcher

    @ViewBuilder
    private func renderBlock(entry: BlockDiffEntry) -> some View {
        if let block = entry.currentBlock ?? entry.baselineBlock {
            switch block.kind {
            case .meta:
                magazineMetaStrip(block: block)

            case .summary:
                Text(magazineInlineAttributed(block.content))
                    .font(songtiFont(size: 13.5))
                    .foregroundStyle(theme.secondaryText)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)

            case .discipline:
                magazineRuleCallout(block: block)

            case .decision:
                magazineDecisionRow(block: block)

            case .specs, .io:
                magazineSpecSection(block: block)

            case .pitfalls, .sources, .openQuestions, .log, .custom:
                magazineTitledSection(block: block)

            case .media:
                if let media = block.media {
                    BDMMediaBlockView(
                        item: media,
                        workspaceRootURL: workspaceRootURL,
                        onPreviewFile: onPreviewFile
                    )
                }

            case .gallery:
                if let gallery = block.gallery {
                    BDMGalleryBlockView(
                        spec: gallery,
                        workspaceRootURL: workspaceRootURL,
                        onPreviewFile: onPreviewFile
                    )
                }

            case .layout:
                if let spec = block.layout {
                    switch spec.type {
                    case .hero:
                        mastheadView(spec: spec)
                    case .columns:
                        twoColumnEditorialBlock(spec: spec)
                    case .split, .cards, .timeline, .custom:
                        BDMLayoutBlockView(
                            spec: spec,
                            workspaceRootURL: workspaceRootURL,
                            onPreviewFile: onPreviewFile
                        )
                    }
                }

            case .markdown:
                magazineMarkdownBlock(block.content)
            }
        }
    }

    // MARK: - Centered Print Masthead (`<layout type: hero>`)

    private func mastheadView(spec: BDMLayoutSpec) -> some View {
        VStack(spacing: 4) {
            if let eyebrow = spec.eyebrow, !eyebrow.isEmpty {
                Text(eyebrow.uppercased())
                    .font(.system(size: 9.5, weight: .semibold))
                    .tracking(1.6)
                    .foregroundStyle(theme.accentText)
                    .padding(.bottom, 2)
            }

            if let title = spec.title, !title.isEmpty {
                Text(title)
                    .font(songtiFont(size: 28, weight: .medium))
                    .foregroundStyle(theme.titleInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let accent = spec.accent, !accent.isEmpty {
                Text(accent)
                    .font(.custom("Georgia-Italic", size: 36))
                    .foregroundStyle(theme.accentText)
                    .padding(.vertical, -2)
            }

            if let after = spec.titleAfter, !after.isEmpty {
                Text(after)
                    .font(songtiFont(size: 27, weight: .medium))
                    .foregroundStyle(theme.titleInk)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let subtitle = spec.subtitle, !subtitle.isEmpty {
                Text(magazineInlineAttributed(subtitle))
                    .font(songtiFont(size: 12).italic())
                    .foregroundStyle(theme.mutedText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 5)
            }

            if !spec.pills.isEmpty {
                HStack(spacing: 6) {
                    ForEach(spec.pills, id: \.self) { pill in
                        Text(pill)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(theme.accentText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(Capsule().fill(theme.accentSoft))
                    }
                }
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .textSelection(.enabled)
    }

    // MARK: - 2-Column Editorial Block (`<layout type: columns>`)

    private func twoColumnEditorialBlock(spec: BDMLayoutSpec) -> some View {
        let cols = max(1, min(3, spec.columns ?? min(2, max(1, spec.sections.count))))
        let rows: [[BDMLayoutSection]] = stride(from: 0, to: spec.sections.count, by: cols).map { start in
            Array(spec.sections[start..<min(start + cols, spec.sections.count)])
        }

        return VStack(alignment: .leading, spacing: 14) {
            if let title = spec.title, !title.isEmpty {
                Text(title)
                    .font(songtiFont(size: 17, weight: .semibold))
                    .foregroundStyle(theme.titleInk)
            }

            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: 20) {
                    ForEach(Array(row.enumerated()), id: \.element.id) { idx, section in
                        if idx > 0 {
                            Rectangle()
                                .fill(theme.hairline)
                                .frame(width: 0.85)
                                .frame(maxHeight: .infinity)
                        }
                        magazineColumn(section: section)
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
            }
        }
    }

    private func magazineColumn(section: BDMLayoutSection) -> some View {
        let paragraphs = splitParagraphs(section.body)

        return VStack(alignment: .leading, spacing: 10) {
            if let badge = section.badge, !badge.isEmpty {
                Text(badge.uppercased())
                    .font(.system(size: 9.5, weight: .semibold))
                    .tracking(1.5)
                    .foregroundStyle(theme.accentText.opacity(0.88))
            }

            if let title = section.title, !title.isEmpty {
                Text(title)
                    .font(songtiFont(size: 18, weight: .semibold))
                    .foregroundStyle(theme.titleInk)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 2)
                    .textSelection(.enabled)
            }

            if let mediaSrc = section.mediaSrc, !mediaSrc.isEmpty {
                if let firstPara = paragraphs.first {
                    magazineParagraph(firstPara, dropcap: section.dropcap)
                }

                magazineInlineFigure(src: mediaSrc, caption: section.mediaCaption)
                    .padding(.vertical, 4)

                ForEach(Array(paragraphs.dropFirst().enumerated()), id: \.offset) { _, para in
                    magazineParagraph(para, dropcap: false)
                }
            } else {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { idx, para in
                    magazineParagraph(para, dropcap: section.dropcap && idx == 0)
                }
            }
        }
    }

    // MARK: - True Drop Cap (首字下沉) & Serif Book Paragraph

    @ViewBuilder
    private func magazineParagraph(_ text: String, dropcap: Bool) -> some View {
        if dropcap, let firstChar = text.first, text.count > 12 {
            let rest = String(text.dropFirst())
            let splitCount = min(rest.count, 24)
            let splitIdx = rest.index(rest.startIndex, offsetBy: splitCount)
            let besideText = String(rest[..<splitIdx])
            let belowText = String(rest[splitIdx...])

            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .top, spacing: 8) {
                    Text(String(firstChar))
                        .font(songtiFont(size: 42, weight: .regular))
                        .foregroundStyle(theme.titleInk)
                        .lineLimit(1)
                        .padding(.top, -5)
                        .padding(.bottom, -5)

                    Text(magazineInlineAttributed(besideText))
                        .font(songtiFont(size: 13))
                        .foregroundStyle(theme.bodyInk)
                        .lineSpacing(5.5)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                if !belowText.isEmpty {
                    Text(magazineInlineAttributed(belowText))
                        .font(songtiFont(size: 13))
                        .foregroundStyle(theme.bodyInk)
                        .lineSpacing(5.5)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .textSelection(.enabled)
        } else {
            Text(magazineInlineAttributed(text))
                .font(songtiFont(size: 13))
                .foregroundStyle(theme.bodyInk)
                .lineSpacing(5.5)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
    }

    private func magazineInlineFigure(src: String, caption: String?) -> some View {
        let url = resolveWorkspaceMediaURL(src: src, workspaceRootURL: workspaceRootURL)
        return VStack(alignment: .center, spacing: 5) {
            if let url, let nsImage = WorkspaceImageCache.shared.image(for: url) {
                Button {
                    onPreviewFile(url)
                } label: {
                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("点击使用 QuickLook 放大查看图表")
            }

            if let caption, !caption.isEmpty {
                Text(caption)
                    .font(songtiFont(size: 10.5).italic())
                    .foregroundStyle(theme.mutedText)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2.5)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Universal Magazine Rendering for Standard BDM Blocks (`<meta>`, `<decision>`, `<specs>`, `<discipline>`, `<markdown>`, etc.)

    private func magazineMetaStrip(block: BDMBlock) -> some View {
        let map = Dictionary(uniqueKeysWithValues: block.keyValues.map { ($0.key.lowercased(), $0.value) })
        let status = map["status"] ?? map["状态"]
        let owner = map["owner"] ?? map["负责人"]
        let updated = map["updated"] ?? map["更新日期"]
        let rawTags = map["tags"] ?? map["标签"] ?? ""
        let tags = rawTags
            .components(separatedBy: CharacterSet(charactersIn: ",，"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return HStack(spacing: 10) {
            if let status, !status.isEmpty {
                HStack(spacing: 5) {
                    Circle().fill(theme.accent).frame(width: 5.5, height: 5.5)
                    Text(status)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.accentText)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(theme.accentSoft))
            }
            if let owner, !owner.isEmpty {
                Text(owner)
                    .font(songtiFont(size: 11.5))
                    .foregroundStyle(theme.mutedText)
            }
            if let updated, !updated.isEmpty {
                Text("· \(updated)")
                    .font(songtiFont(size: 11.5))
                    .foregroundStyle(theme.mutedText)
            }
            if !tags.isEmpty {
                HStack(spacing: 5) {
                    ForEach(tags, id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(theme.secondaryText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 4).fill(theme.inlineCodeBg))
                    }
                }
            }
        }
    }

    /// Borderless 2-column ADR layout in Songti Magazine typography (supports v2 `@decision ADR-001 ...` & legacy v1)
    private func magazineDecisionRow(block: BDMBlock) -> some View {
        let titleKV = block.keyValues.first(where: {
            let k = $0.key.lowercased()
            return k == "标题" || k == "title"
        })
        let otherKVs = block.keyValues.filter { $0.id != titleKV?.id }
        let parsed: (prefix: String?, title: String)? = {
            if let ct = block.decisionCodeAndTitle {
                return (ct.code, ct.title)
            }
            if let titleKV {
                return splitDecisionPrefix(titleKV.value)
            }
            return nil
        }()
        let leftWidth: CGFloat = 92

        return VStack(alignment: .leading, spacing: 6) {
            if let parsed {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(parsed.prefix ?? "决策")
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.accentText)
                        .frame(width: leftWidth, alignment: .leading)
                    Text(parsed.title)
                        .font(songtiFont(size: 16, weight: .semibold))
                        .foregroundStyle(theme.titleInk)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.bottom, 1)
            }

            if !otherKVs.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(otherKVs) { kv in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(kv.key)
                                .font(songtiFont(size: 12.5))
                                .foregroundStyle(theme.mutedText)
                                .frame(width: leftWidth, alignment: .leading)
                            Text(magazineInlineAttributed(kv.value))
                                .font(songtiFont(size: 13))
                                .foregroundStyle(theme.bodyInk)
                                .lineSpacing(5)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            } else if parsed == nil {
                magazineParagraph(block.content, dropcap: false)
            }
        }
        .textSelection(.enabled)
    }

    private func splitDecisionPrefix(_ raw: String) -> (prefix: String?, title: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let spaceIdx = trimmed.firstIndex(of: " ") else { return (nil, trimmed) }
        let head = String(trimmed[..<spaceIdx])
        let rest = String(trimmed[trimmed.index(after: spaceIdx)...]).trimmingCharacters(in: .whitespaces)
        if head.contains("-") && head.count <= 14 && head.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) && !rest.isEmpty {
            return (head, rest)
        }
        return (nil, trimmed)
    }

    private func magazineSpecSection(block: BDMBlock) -> some View {
        let heading = block.kind == .specs ? "规格参数" : "输入输出"
        return VStack(alignment: .leading, spacing: 8) {
            Text(heading)
                .font(songtiFont(size: 15.5, weight: .semibold))
                .foregroundStyle(theme.titleInk)

            if !block.keyValues.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(block.keyValues) { kv in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(kv.key)
                                .font(songtiFont(size: 12.5))
                                .foregroundStyle(theme.mutedText)
                                .frame(width: 112, alignment: .leading)
                            Text(magazineInlineAttributed(kv.value))
                                .font(songtiFont(size: 13))
                                .foregroundStyle(theme.bodyInk)
                                .lineSpacing(4.5)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            } else {
                magazineParagraph(block.content, dropcap: false)
            }
        }
        .textSelection(.enabled)
    }

    private func magazineTitledSection(block: BDMBlock) -> some View {
        let heading: String = {
            switch block.kind {
            case .pitfalls: return "避坑清单"
            case .sources: return "参考来源"
            case .openQuestions: return "待决问题"
            case .log: return "变更日志"
            default: return block.tag.replacingOccurrences(of: "_", with: " ").capitalized
            }
        }()

        let lines = block.content
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }

        return VStack(alignment: .leading, spacing: 7) {
            Text(heading)
                .font(songtiFont(size: 15.5, weight: .semibold))
                .foregroundStyle(theme.titleInk)

            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(magazineInlineAttributed(line.trimmingCharacters(in: .whitespaces)))
                        .font(songtiFont(size: 13))
                        .foregroundStyle(theme.bodyInk)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .textSelection(.enabled)
    }

    private func magazineRuleCallout(block: BDMBlock) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text((block.disciplineLabel ?? "法则 · RULE").uppercased())
                .font(.system(size: 9.5, weight: .semibold))
                .tracking(1.4)
                .foregroundStyle(theme.accentText)

            Text(magazineInlineAttributed(block.disciplineBody))
                .font(songtiFont(size: 13).italic())
                .foregroundStyle(Color(hex: 0x263144))
                .lineSpacing(5.5)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(theme.accentSoft)
        )
    }

    private func magazineMarkdownBlock(_ markdown: String) -> some View {
        let lines = markdown.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        return VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, rawLine in
                let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty {
                    EmptyView()
                } else if trimmed.hasPrefix("#") {
                    let hashes = trimmed.prefix(while: { $0 == "#" })
                    let title = String(trimmed.dropFirst(hashes.count)).trimmingCharacters(in: .whitespaces)
                    Text(magazineInlineAttributed(title))
                        .font(songtiFont(size: hashes.count <= 2 ? 17 : 14.5, weight: .semibold))
                        .foregroundStyle(theme.titleInk)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                } else {
                    Text(magazineInlineAttributed(trimmed))
                        .font(songtiFont(size: 13))
                        .foregroundStyle(theme.bodyInk)
                        .lineSpacing(5.5)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .textSelection(.enabled)
    }

    // MARK: - Helpers

    private func songtiFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        Font.custom("Songti SC", size: size).weight(weight)
    }

    private func splitParagraphs(_ text: String) -> [String] {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private func magazineInlineAttributed(_ raw: String) -> AttributedString {
        var processed = raw
        for token in [".md", "expectedDocHash", "rename"] {
            let wrapped = "`\(token)`"
            if processed.contains(token) && !processed.contains(wrapped) {
                processed = processed.replacingOccurrences(of: token, with: wrapped)
            }
        }
        var attributed: AttributedString
        if let parsed = try? AttributedString(
            markdown: processed,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            attributed = parsed
        } else {
            attributed = AttributedString(processed)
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
}

// MARK: - Pale-Pink Hover Diff Wrapper for Magazine Blocks

private struct MagazineDiffWrapper<Content: View>: View {
    let entry: BlockDiffEntry
    let onAccept: (String) -> Void
    let onRevert: (String) -> Void
    @ViewBuilder let content: () -> Content

    @Environment(\.bdmTheme) private var theme
    @State private var isHovering: Bool = false
    @State private var showBaseline: Bool = false

    private var showFloatingBar: Bool {
        entry.hasChanges && (isHovering || showBaseline || CommandLine.arguments.contains("--preview-hover"))
    }

    var body: some View {
        if entry.hasChanges {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(theme.diffAccent)
                        .frame(width: 3)
                    content()
                        .padding(.leading, 13)
                        .padding(.trailing, 14)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(theme.diffTintBg)
                )
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    HStack(spacing: 7) {
                        Text("Agent 刚更新")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.mutedText)
                        Rectangle().fill(theme.hairline).frame(width: 1, height: 10)
                        if entry.status == .modified {
                            Button(showBaseline ? "隐藏原稿" : "对比") { showBaseline.toggle() }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(theme.secondaryText)
                        }
                        Button("接受") { onAccept(entry.blockID) }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 2.5)
                            .background(RoundedRectangle(cornerRadius: 5).fill(theme.accent))
                        Button("还原") { onRevert(entry.blockID) }
                            .buttonStyle(.plain)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(theme.diffTintBg.opacity(0.96)))
                    .padding(.top, 8)
                    .padding(.trailing, 10)
                    .opacity(showFloatingBar ? 1.0 : 0.0)
                    .allowsHitTesting(showFloatingBar)
                    .animation(.easeInOut(duration: 0.14), value: showFloatingBar)
                }

                if showBaseline, let base = entry.baselineBlock {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("修改前基线内容：")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(theme.mutedText)
                        Text(base.content)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 6).fill(theme.inlineCodeBg))
                }
            }
            .onHover { isHovering = $0 }
        } else {
            content()
        }
    }
}
