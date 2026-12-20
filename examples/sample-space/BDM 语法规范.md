<meta>
title: BDM 语法规范速查
status: active
owner: design-system
tags: bdm, syntax, markdown, palette
updated: 2026-04-19
</>

<summary>
Knowledge Base BDM（Banana Document Markup）是一套向下 100% 兼容标准 Markdown 的扁平语义文档语法，专为纸张阅读体验与 AI 块级解析而生。
</>

<specs>
纸张底色: #FAFAF7（低眩光温润纸感）
标签色值: #2E7D52（鼠尾草绿，Monospace）
键名色值: #9A5B13（暖琥珀棕，Monospace）
正文色值: #242422（深炭黑，行高 1.75）
纪律高亮: #F3F2EC（无边框 6px 圆角轻高亮）
聚焦编辑: #F2F1EA（当前编辑块底色，零抖动）
</>

<discipline>
所有 BDM 块均不缩进、不套壳；开标签使用小写蛇形命名 <tag_name>，闭标签统一为 </>。标准 Markdown 段落可直接穿插在任意两个 BDM 块之间。
</>

## 标准标签速查

- `<meta>`：文档元信息，支持 `title`、`status`、`owner`、`tags`、`updated` 等键值行。
- `<summary>`：一两句话概括整篇文档的核心结论。
- `<discipline>`：不可违背的约束与红线，渲染为 `#F3F2EC` 轻高亮块。
- `<decision>`：记录重要架构、产品或流程决策及其背景与取舍。
- `<specs>` / `<io>`：以齐左两列网格呈现关键参数或输入输出契约。
- `<pitfalls>` / `<sources>` / `<open_questions>` / `<log>`：沉淀避坑经验、参考资料、待决问题与时间线日志。

### 围栏代码块示例

```markdown
<decision>
采用本地 SQLite FTS5 作为全文检索索引，索引文件可随时从纯文本 .md 目录重建。
</>
```

<sources>
docs/bdm-kb-syntax.md — 完整 Knowledge Base BDM v1 语法与 CLI / MCP 协议定义
</>
