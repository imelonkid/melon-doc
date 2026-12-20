import Foundation

/// Persists `ChatSession` records as atomic JSON files under `<workspaceRoot>/.melon-doc/chats/<uuid>.json`.
public final class ChatStore: @unchecked Sendable {
    public let workspaceRootURL: URL
    public let chatsDirectoryURL: URL

    private let lock = NSLock()
    private let fileManager = FileManager.default
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(workspaceRootURL: URL) throws {
        let resolved = workspaceRootURL.resolvingSymlinksInPath().standardizedFileURL
        self.workspaceRootURL = resolved
        self.chatsDirectoryURL = resolved
            .appendingPathComponent(".melon-doc", isDirectory: true)
            .appendingPathComponent("chats", isDirectory: true)

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        try fileManager.createDirectory(at: chatsDirectoryURL, withIntermediateDirectories: true)
    }

    /// Lists all persisted sessions sorted by `updatedAt` descending.
    public func listSessions() throws -> [ChatSession] {
        try lock.withLock {
            try listSessionsLocked()
        }
    }

    /// Loads a single session by UUID, returning `nil` if it does not exist.
    public func loadSession(id: UUID) throws -> ChatSession? {
        try lock.withLock {
            let url = sessionURL(for: id)
            guard fileManager.fileExists(atPath: url.path) else { return nil }
            do {
                let data = try Data(contentsOf: url)
                return try decoder.decode(ChatSession.self, from: data)
            } catch {
                throw WorkspaceError.ioError("Failed to decode chat session \(id.uuidString): \(error.localizedDescription)")
            }
        }
    }

    /// Atomically saves a `ChatSession` via temporary file + POSIX `rename`.
    public func saveSession(_ session: ChatSession) throws {
        try lock.withLock {
            try saveSessionLocked(session)
        }
    }

    /// Deletes a persisted session if it exists.
    public func deleteSession(id: UUID) throws {
        try lock.withLock {
            let url = sessionURL(for: id)
            guard fileManager.fileExists(atPath: url.path) else { return }
            do {
                try fileManager.removeItem(at: url)
            } catch {
                throw WorkspaceError.ioError("Failed to delete chat session \(id.uuidString): \(error.localizedDescription)")
            }
        }
    }

    /// Seeds 3 starter sessions if `.melon-doc/chats/` is currently empty, returning all sessions sorted by `updatedAt` descending.
    @discardableResult
    public func createDefaultSessionsIfEmpty(sampleDocPaths: [String] = []) throws -> [ChatSession] {
        try lock.withLock {
            let existing = try listSessionsLocked()
            if !existing.isEmpty {
                return existing
            }

            let now = Date()
            let adrDoc = sampleDocPaths.first(where: { $0.contains("架构决策") }) ?? sampleDocPaths.first
            let syntaxDoc = sampleDocPaths.first(where: { $0.contains("BDM") || $0.contains("语法") })
            let monographDoc = sampleDocPaths.first(where: { $0.contains("AI") && $0.contains("技能") })

            let s1Mounted = [adrDoc].compactMap { $0 }
            let session1 = ChatSession(
                title: "知识库维护助手",
                rolePrompt: "你是本地知识库维护助手，擅长使用 BDM v2.0 语义块结构整理、检索、更新决策记录并保留基线快照供人工审阅。",
                mountedDocs: s1Mounted,
                messages: [
                    ChatMessage(
                        role: .user,
                        content: "帮我检查当前空间的架构决策记录，并说明如何通过块级 Diff 安全维护文档。",
                        timestamp: now.addingTimeInterval(-180)
                    ),
                    ChatMessage(
                        role: .assistant,
                        content: """
                        已挂载本地知识库空间并完成结构检查：

                        1. **唯一事实源**：所有文档以纯文本 `.md`（BDM v2.0 `@block` 语法）保存在本地目录，零闭标签、天然兼容 Git。
                        2. **安全块级审阅**：通过本对话或 MCP 工具对 `@decision`、`@rule`、`@summary` 等块执行原子更新后，基线快照会自动保留，并在对话与画布中生成**浅粉待审阅卡片**，支持一键「查看文档」「接受」或「还原」。
                        3. 你可以直接发送维护指令（例如「更新决策记录」或「检索 FTS5」），或在下方点击 `@引用文档` 挂载更多上下文。
                        """,
                        timestamp: now.addingTimeInterval(-165)
                    )
                ],
                topics: [
                    ChatTopic(title: "默认话题", createdAt: now.addingTimeInterval(-180), messages: [])
                ],
                createdAt: now.addingTimeInterval(-180),
                updatedAt: now.addingTimeInterval(-165)
            )

            let s2Mounted = [syntaxDoc].compactMap { $0 }
            let session2 = ChatSession(
                title: "BDM v2.0 语法与检索问答",
                rolePrompt: "你是 BDM v2.0 协议专家，熟悉三层解耦架构（Spec -> Parser -> Multi-Theme Renderer）与 SQLite3 FTS5 检索。",
                mountedDocs: s2Mounted,
                messages: [
                    ChatMessage(
                        role: .assistant,
                        content: "你可以随时询问 BDM v2.0 的 `@hero`、`@columns`、`@rule`、`@media` 写法，或让我检索工作区内的任意技术规格与避坑记录。",
                        timestamp: now.addingTimeInterval(-3600)
                    )
                ],
                topics: [
                    ChatTopic(title: "默认话题", createdAt: now.addingTimeInterval(-3600), messages: [])
                ],
                createdAt: now.addingTimeInterval(-3600),
                updatedAt: now.addingTimeInterval(-3600)
            )

            let s3Mounted = [monographDoc].compactMap { $0 }
            let session3 = ChatSession(
                title: "书刊长文润色与结构审阅",
                rolePrompt: "你是出版级中文技术编辑，擅长使用 @hero、@columns、@rule 与 @media 组织高可读性的知识库长文。",
                mountedDocs: s3Mounted,
                messages: [
                    ChatMessage(
                        role: .assistant,
                        content: "已准备好审阅你的长文结构。需要补充 `@rule` 核心法则、调整 `@columns 2` 分栏节奏，还是核对图文引用？",
                        timestamp: now.addingTimeInterval(-7200)
                    )
                ],
                topics: [
                    ChatTopic(title: "默认话题", createdAt: now.addingTimeInterval(-7200), messages: [])
                ],
                createdAt: now.addingTimeInterval(-7200),
                updatedAt: now.addingTimeInterval(-7200)
            )

            for s in [session1, session2, session3] {
                try saveSessionLocked(s)
            }
            return [session1, session2, session3]
        }
    }

    // MARK: - Private Helpers

    private func sessionURL(for id: UUID) -> URL {
        chatsDirectoryURL.appendingPathComponent("\(id.uuidString).json", isDirectory: false)
    }

    private func listSessionsLocked() throws -> [ChatSession] {
        guard fileManager.fileExists(atPath: chatsDirectoryURL.path) else {
            return []
        }
        let urls: [URL]
        do {
            urls = try fileManager.contentsOfDirectory(
                at: chatsDirectoryURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
        } catch {
            throw WorkspaceError.ioError("Failed to list chat sessions: \(error.localizedDescription)")
        }

        var sessions: [ChatSession] = []
        for url in urls where url.pathExtension.lowercased() == "json" {
            if let data = try? Data(contentsOf: url),
               let session = try? decoder.decode(ChatSession.self, from: data)
            {
                sessions.append(session)
            }
        }
        return sessions.sorted { $0.updatedAt > $1.updatedAt }
    }

    private func saveSessionLocked(_ session: ChatSession) throws {
        try fileManager.createDirectory(at: chatsDirectoryURL, withIntermediateDirectories: true)
        let targetURL = sessionURL(for: session.id)
        let tempURL = chatsDirectoryURL.appendingPathComponent(".\(session.id.uuidString).tmp.\(UUID().uuidString)")

        do {
            let data = try encoder.encode(session)
            try data.write(to: tempURL, options: [])
            if rename(tempURL.path, targetURL.path) != 0 {
                let code = errno
                try? fileManager.removeItem(at: tempURL)
                throw WorkspaceError.ioError("POSIX rename failed for chat session with errno \(code)")
            }
        } catch let err as WorkspaceError {
            throw err
        } catch {
            try? fileManager.removeItem(at: tempURL)
            throw WorkspaceError.ioError("Failed to save chat session: \(error.localizedDescription)")
        }
    }
}
