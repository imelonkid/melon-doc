@meta
title: BDM v2.0 语法规范速查
status: active
owner: design-system
tags: bdm-v2, syntax, markdown, architecture
updated: 2026-04-20

@summary
BDM v2.0（Banana Document Markup）是一套无闭标签、100% 兼容标准 Markdown 的扁平语义文档协议，以 @block 行首声明取代传统闭合标签，实现语义规范、AST 解析与多主题渲染的三层解耦。

@specs
块声明语法: 行首顶格 @<tag> [inline-arg]，自然闭合（零 </>）
结构 / 元信息: @meta、@specs、@io
布局 / 叙事: @hero、@columns <2|3>、@split [ratio]、@cards [2|3]、@timeline、@summary、@md
决策 / 规则: @decision [id & title]、@rule [label]、@pitfalls、@open_questions、@sources、@log
多媒体资源: @media <src>、@gallery [2|3]
兼容策略: 向下兼容标准 Markdown 与 v1 <tag>...</> 历史文档

@rule 语法铁律
所有 BDM v2.0 块均不缩进、不写闭标签 </>、不嵌 CSS 或颜色代码；多分区布局使用 --- 切分，正文直接书写标准 Markdown（无需 body: 前缀）。

@md
## 快速书写示例

```markdown
@decision ADR-001 本地纯文本目录作为唯一事实源
结论: 采用本地 SQLite FTS5 作为全文检索索引，索引文件可随时从纯文本 .md 目录重建。
理由: 零云端锁定，天然兼容 Git 与多端同步。

@rule 法则 · RULE
所有写入必须采用临时文件加 POSIX 原子重命名落盘。
```

@sources
docs/bdm-v2-spec.md — 完整 BDM v2.0 协议规范与 CLI / MCP 块级原语定义
docs/bdm-kb-syntax.md — BDM v1.1 历史兼容规范
