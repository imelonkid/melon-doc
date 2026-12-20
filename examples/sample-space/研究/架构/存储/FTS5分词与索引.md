<meta>
title: FTS5 分词与增量索引策略
status: active
owner: architecture
tags: sqlite, fts5, search, indexing
updated: 2026-04-19
</>

<summary>
面向中英文混合知识库的 SQLite FTS5 检索配置与增量刷新约定，确保数千篇文档下仍保持即时响应。
</>

<discipline>
所有索引写入必须在后台串行执行器中完成，严禁阻塞主线程 UI；FSEvents 监听必须过滤 .melon-doc 与 .sqlite-wal/-shm 临时文件，防止触发自循环重建。
</>

<specs>
分词模式: unicode61 + 前缀匹配（兼容中文子串与英文词干）
单文档刷新: 按 relativePath 删除旧块记录后批量写入新块
并发等待: sqlite3_busy_timeout = 5000ms
</>

<pitfalls>
1. 未设置 busy_timeout 时，CLI 与桌面端同时写入容易触发 SQLITE_BUSY。
2. 忘记忽略原子写产生的 .tmp 临时文件会导致重复扫描。
</>
