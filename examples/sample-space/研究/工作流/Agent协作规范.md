<meta>
title: Agent 块级协作规范
status: active
owner: workflow
tags: agent, mcp, bdm, diff
updated: 2026-04-19
</>

<summary>
约定 AI Agent 在本地知识库中执行阅读、检索、块级修订与人工审阅交接的标准动作。
</>

<io>
输入: 用户自然语言指令、目标 Space 路径
输出: 最小粒度的 BDM 块修改（保留基线快照供桌面端审阅）
工具: list_documents, search_documents, read_blocks, update_block, append_block
</>

<discipline>
Agent 发起块级修改时不直接覆写基线快照，让用户在桌面端阅读模式中通过「对比 · 接受 · 还原」完成最终确认。
</>

## 协作检查清单

1. 先检索再落笔，避免重复创建同主题文档。
2. 写入时携带 `expectedDocHash`，遇到冲突先重新读取。
3. 结论性更新优先写入 `<decision>` 或 `<log>`，保持正文结构清晰。
