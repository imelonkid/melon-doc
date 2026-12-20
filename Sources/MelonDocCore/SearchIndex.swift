import Foundation
import SQLite3

/// A single full-text / block-level search match from `SearchIndex`.
public struct SearchMatch: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String { "\(relativePath)::\(blockID)" }
    public let relativePath: String
    public let title: String
    public let blockID: String
    public let tag: String
    public let snippet: String
    public let rank: Double

    public init(
        relativePath: String,
        title: String,
        blockID: String,
        tag: String,
        snippet: String,
        rank: Double
    ) {
        self.relativePath = relativePath
        self.title = title
        self.blockID = blockID
        self.tag = tag
        self.snippet = snippet
        self.rank = rank
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Derived SQLite3 FTS5 search index stored at `<workspace>/.melon-doc/index.sqlite` (rebuildable anytime).
public final class SearchIndex: @unchecked Sendable {
    private let dbPath: String
    private let lock = NSLock()
    private var db: OpaquePointer?

    /// Opens or creates a SQLite3 FTS5 database at `databaseURL`.
    public init(databaseURL: URL) throws {
        let dir = databaseURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.dbPath = databaseURL.path
        try openAndInitialize()
    }

    /// Creates an in-memory SQLite3 FTS5 database (useful for testing).
    public init(inMemory: Bool = true) throws {
        self.dbPath = inMemory ? ":memory:" : ""
        try openAndInitialize()
    }

    deinit {
        lock.lock()
        if let db {
            sqlite3_close(db)
            self.db = nil
        }
        lock.unlock()
    }

    /// Indexes or replaces all blocks of a single `BDMDocument`.
    public func index(document: BDMDocument) throws {
        try lock.withLock {
            guard let db else { throw WorkspaceError.sqliteError("Database is closed") }
            try execLocked("BEGIN IMMEDIATE;", db: db)
            do {
                try deleteDocumentLocked(relativePath: document.relativePath, db: db)
                try insertDocumentLocked(document: document, db: db)
                try execLocked("COMMIT;", db: db)
            } catch {
                _ = try? execLocked("ROLLBACK;", db: db)
                throw error
            }
        }
    }

    /// Removes all indexed blocks for `relativePath`.
    public func removeDocument(relativePath: String) throws {
        try lock.withLock {
            guard let db else { throw WorkspaceError.sqliteError("Database is closed") }
            try deleteDocumentLocked(relativePath: relativePath, db: db)
        }
    }

    /// Clears and rebuilds the entire FTS5 index from the given documents.
    public func rebuild(documents: [BDMDocument]) throws {
        try lock.withLock {
            guard let db else { throw WorkspaceError.sqliteError("Database is closed") }
            try execLocked("BEGIN IMMEDIATE;", db: db)
            do {
                try execLocked("DELETE FROM blocks_fts;", db: db)
                for doc in documents {
                    try insertDocumentLocked(document: doc, db: db)
                }
                try execLocked("COMMIT;", db: db)
            } catch {
                _ = try? execLocked("ROLLBACK;", db: db)
                throw error
            }
        }
    }

    /// Searches indexed blocks using FTS5 trigram matching (with seamless LIKE fallback for short 1-2 char queries).
    public func search(query: String, tag: String? = nil, limit: Int = 20) throws -> [SearchMatch] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let safeLimit = max(1, min(limit, 200))
        let normalizedTag = tag?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        return try lock.withLock {
            guard let db else { throw WorkspaceError.sqliteError("Database is closed") }

            let tokens = trimmed
                .split(whereSeparator: { $0.isWhitespace })
                .map(String.init)
                .filter { !$0.isEmpty }

            let canUseTrigramFTS = !tokens.isEmpty && tokens.allSatisfy { $0.count >= 3 }
            if canUseTrigramFTS {
                let ftsResults = try searchFTSLocked(
                    tokens: tokens,
                    tag: normalizedTag,
                    limit: safeLimit,
                    db: db
                )
                if !ftsResults.isEmpty {
                    return ftsResults
                }
            }

            // Fallback to LIKE search (essential for 1-2 char CJK/ASCII terms like "AI" or "决策")
            return try searchLikeLocked(
                query: trimmed,
                tokens: tokens,
                tag: normalizedTag,
                limit: safeLimit,
                db: db
            )
        }
    }

    // MARK: - Private SQLite Helpers

    private func openAndInitialize() throws {
        try lock.withLock {
            var handle: OpaquePointer?
            let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
            let rc = sqlite3_open_v2(dbPath, &handle, flags, nil)
            guard rc == SQLITE_OK, let handle else {
                let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "sqlite3_open_v2 failed (\(rc))"
                if let handle { sqlite3_close(handle) }
                throw WorkspaceError.sqliteError(msg)
            }
            self.db = handle

            sqlite3_busy_timeout(handle, 5000)
            try execLocked("PRAGMA journal_mode=WAL;", db: handle)
            try execLocked("PRAGMA synchronous=NORMAL;", db: handle)
            try execLocked("PRAGMA temp_store=MEMORY;", db: handle)
            try execLocked(
                """
                CREATE VIRTUAL TABLE IF NOT EXISTS blocks_fts USING fts5(
                    relative_path UNINDEXED,
                    doc_title,
                    block_id UNINDEXED,
                    tag UNINDEXED,
                    content,
                    tokenize='trigram'
                );
                """,
                db: handle
            )
        }
    }

    private func execLocked(_ sql: String, db: OpaquePointer) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
        if rc != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "SQLite error \(rc)"
            if let errMsg { sqlite3_free(errMsg) }
            throw WorkspaceError.sqliteError(msg)
        }
    }

    private func deleteDocumentLocked(relativePath: String, db: OpaquePointer) throws {
        let sql = "DELETE FROM blocks_fts WHERE relative_path = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw WorkspaceError.sqliteError(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, relativePath, -1, SQLITE_TRANSIENT)
        let rc = sqlite3_step(stmt)
        guard rc == SQLITE_DONE else {
            throw WorkspaceError.sqliteError(String(cString: sqlite3_errmsg(db)))
        }
    }

    private func insertDocumentLocked(document: BDMDocument, db: OpaquePointer) throws {
        let sql = "INSERT INTO blocks_fts (relative_path, doc_title, block_id, tag, content) VALUES (?, ?, ?, ?, ?);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw WorkspaceError.sqliteError(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }

        let title = document.title
        for block in document.blocks {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            sqlite3_bind_text(stmt, 1, document.relativePath, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, title, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, block.id, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 4, block.tag.lowercased(), -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, block.content, -1, SQLITE_TRANSIENT)

            let rc = sqlite3_step(stmt)
            guard rc == SQLITE_DONE else {
                throw WorkspaceError.sqliteError(String(cString: sqlite3_errmsg(db)))
            }
        }
    }

    private func searchFTSLocked(
        tokens: [String],
        tag: String?,
        limit: Int,
        db: OpaquePointer
    ) throws -> [SearchMatch] {
        // Quote each token safely for FTS5 phrase/trigram matching
        let matchExpr = tokens
            .map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
            .joined(separator: " ")

        var sql = """
            SELECT relative_path, doc_title, block_id, tag,
                   snippet(blocks_fts, 4, '[', ']', '…', 24),
                   bm25(blocks_fts)
            FROM blocks_fts
            WHERE blocks_fts MATCH ?
            """
        if let tag, !tag.isEmpty {
            sql += " AND tag = ?"
        }
        sql += " ORDER BY bm25(blocks_fts) ASC LIMIT ?;"

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw WorkspaceError.sqliteError(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }

        var paramIdx: Int32 = 1
        sqlite3_bind_text(stmt, paramIdx, matchExpr, -1, SQLITE_TRANSIENT)
        paramIdx += 1
        if let tag, !tag.isEmpty {
            sqlite3_bind_text(stmt, paramIdx, tag, -1, SQLITE_TRANSIENT)
            paramIdx += 1
        }
        sqlite3_bind_int(stmt, paramIdx, Int32(limit))

        var matches: [SearchMatch] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let path = columnString(stmt, 0)
            let title = columnString(stmt, 1)
            let blockID = columnString(stmt, 2)
            let blockTag = columnString(stmt, 3)
            let snippet = columnString(stmt, 4)
            let rank = sqlite3_column_double(stmt, 5)
            matches.append(SearchMatch(
                relativePath: path,
                title: title,
                blockID: blockID,
                tag: blockTag,
                snippet: snippet,
                rank: rank
            ))
        }
        return matches
    }

    private func searchLikeLocked(
        query: String,
        tokens: [String],
        tag: String?,
        limit: Int,
        db: OpaquePointer
    ) throws -> [SearchMatch] {
        let searchTerms = tokens.isEmpty ? [query] : tokens
        var clauses: [String] = []
        for _ in searchTerms {
            clauses.append("(content LIKE ? OR doc_title LIKE ?)")
        }
        if let tag, !tag.isEmpty {
            clauses.append("tag = ?")
        }

        let sql = """
            SELECT relative_path, doc_title, block_id, tag, content
            FROM blocks_fts
            WHERE \(clauses.joined(separator: " AND "))
            LIMIT ?;
            """

        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw WorkspaceError.sqliteError(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }

        var paramIdx: Int32 = 1
        for term in searchTerms {
            let pattern = "%\(term)%"
            sqlite3_bind_text(stmt, paramIdx, pattern, -1, SQLITE_TRANSIENT)
            paramIdx += 1
            sqlite3_bind_text(stmt, paramIdx, pattern, -1, SQLITE_TRANSIENT)
            paramIdx += 1
        }
        if let tag, !tag.isEmpty {
            sqlite3_bind_text(stmt, paramIdx, tag, -1, SQLITE_TRANSIENT)
            paramIdx += 1
        }
        sqlite3_bind_int(stmt, paramIdx, Int32(limit))

        var matches: [SearchMatch] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let path = columnString(stmt, 0)
            let title = columnString(stmt, 1)
            let blockID = columnString(stmt, 2)
            let blockTag = columnString(stmt, 3)
            let content = columnString(stmt, 4)
            let snippet = makeSnippet(from: content, query: searchTerms.first ?? query)
            matches.append(SearchMatch(
                relativePath: path,
                title: title,
                blockID: blockID,
                tag: blockTag,
                snippet: snippet,
                rank: 0.0
            ))
        }
        return matches
    }

    private func columnString(_ stmt: OpaquePointer?, _ index: Int32) -> String {
        guard let cStr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: cStr)
    }

    private func makeSnippet(from content: String, query: String, radius: Int = 40) -> String {
        let singleLine = content
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let range = singleLine.range(of: query, options: .caseInsensitive) else {
            return String(singleLine.prefix(radius * 2))
        }
        let start = singleLine.index(range.lowerBound, offsetBy: -radius, limitedBy: singleLine.startIndex) ?? singleLine.startIndex
        let end = singleLine.index(range.upperBound, offsetBy: radius, limitedBy: singleLine.endIndex) ?? singleLine.endIndex
        let prefix = start > singleLine.startIndex ? "…" : ""
        let suffix = end < singleLine.endIndex ? "…" : ""
        return "\(prefix)\(singleLine[start..<end])\(suffix)"
    }
}
