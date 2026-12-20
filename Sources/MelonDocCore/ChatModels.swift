import Foundation

/// Role of a participant in a local knowledge-base AI chat session.
public enum ChatRole: String, Codable, Sendable, Equatable, Hashable {
    case user
    case assistant
    case system
}

/// Reference to a pending or applied block-level diff produced during a chat turn.
public struct ChatBlockDiffRef: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: String
    public let relativePath: String
    public let blockID: String
    public let summary: String

    public init(
        id: String? = nil,
        relativePath: String,
        blockID: String,
        summary: String
    ) {
        self.id = id ?? "\(relativePath)::\(blockID)"
        self.relativePath = relativePath
        self.blockID = blockID
        self.summary = summary
    }
}

/// A single message in a `ChatSession` or `ChatTopic`.
public struct ChatMessage: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: UUID
    public let role: ChatRole
    public let content: String
    public let timestamp: Date
    public let diffRefs: [ChatBlockDiffRef]

    public init(
        id: UUID = UUID(),
        role: ChatRole,
        content: String,
        timestamp: Date = Date(),
        diffRefs: [ChatBlockDiffRef] = []
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.timestamp = timestamp
        self.diffRefs = diffRefs
    }
}

/// A saved conversation topic snapshot inside a `ChatSession`.
public struct ChatTopic: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: UUID
    public var title: String
    public let createdAt: Date
    public var messages: [ChatMessage]

    public init(
        id: UUID = UUID(),
        title: String,
        createdAt: Date = Date(),
        messages: [ChatMessage] = []
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.messages = messages
    }
}

/// Persistent local AI chat session stored under `<workspace>/.melon-doc/chats/<uuid>.json`.
public struct ChatSession: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let id: UUID
    public var title: String
    public var rolePrompt: String
    public var mountedDocs: [String]
    public var messages: [ChatMessage]
    public var topics: [ChatTopic]
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        rolePrompt: String = "你是本地知识库维护助手，擅长使用 BDM v2.0 语义块结构整理、检索和审阅文档。",
        mountedDocs: [String] = [],
        messages: [ChatMessage] = [],
        topics: [ChatTopic] = [],
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.rolePrompt = rolePrompt
        self.mountedDocs = mountedDocs
        self.messages = messages
        self.topics = topics
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// Short single-line preview of the most recent message for sidebar conversation lists.
    public var lastMessagePreview: String {
        guard let last = messages.last else { return "暂无消息" }
        let singleLine = last.content
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return singleLine.isEmpty ? "暂无消息" : singleLine
    }
}
