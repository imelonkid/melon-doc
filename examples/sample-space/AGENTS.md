@meta
title: 知识库 Agent 协作手册
status: active
owner: melon-doc
tags: agents, mcp, discipline, workflow
updated: 2026-04-20

@summary
本文件定义了进入当前知识库（Space）的所有 AI Agent 必须遵守的读写协议与块级协作纪律。在修改任何文档前，请先阅读本手册。

@rule 核心纪律
1. 先查后改：修改前必须先调用 read_blocks 获取目标文档的最新 blockId 与 docHash。
2. 原子更新：优先使用 update_block / append_block / delete_block 精确操作单个语义块，避免整篇覆写造成无关段落丢失。
3. 严守并发哈希：写入时务必携带 expectedDocHash；若返回 CONFLICT，必须重新读取后再合并修改。
4. 零缩进无闭标签：新增 BDM v2.0 块必须顶格书写 @<tag> 头部，严禁添加外层包裹、左侧缩进或多余的 </>。

@io
输入: 用户任务描述、目标文档路径与最新 docHash
输出: 最小粒度的 BDM v2.0 语义块变更与简明变更日志
工具: list_documents, search_documents, read_blocks, update_block, append_block, delete_block

@pitfalls
1. 不要在 @meta 或 @specs 中随意嵌套多级缩进，键值行保持「键名: 值」单行扁平结构。
2. 不要将临时思考草稿塞进 @rule 块，未定论的探讨应写入 @open_questions。
3. 修改历史决策时不要直接抹除旧结论，请在 @log 中追加演进记录或新增一条 @decision。

@md
## 推荐协作流程

当 AI Agent 接到知识沉淀或文档修订任务时，建议按以下顺序执行：

1. 使用 `list_documents` 浏览当前知识库目录结构（最多二级），或用 `search_documents` 定位相关语义块。
2. 对目标文档执行 `read_blocks`，确认需要更新的 `blockId`（例如 `summary#0`、`decision#1`）。
3. 调用 `update_block` 或 `append_block` 写入变更，并检查返回的新 `docHash`。

@log
2026-04-20: 升级至 BDM v2.0 无闭标签 @block 协作协议。
2026-04-19: 初始化知识库 Agent 协作手册，确立 MCP 原子块读写与乐观并发校验纪律。
