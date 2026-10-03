# 宠物笔记鸿蒙原生版

这个目录是从 Flutter 版迁移出来的 HarmonyOS 原生 ArkTS/ArkUI 工程骨架。

## 当前已实现

- 4 个底栏：首页宠物对话、分类、笔记、我。
- 笔记列表、搜索、新建、编辑、删除。
- 本地 Vault 数据模型，与 Flutter 版 `Entry/Vault` 字段保持一致。
- 本地 Preferences 持久化。
- 智能对话入口，当前智能体接口留空时返回本地占位回复。
- 本地 RAG：先用轻量关键词/二元片段检索笔记，回复下方展示本轮检索数量。
- 提醒直达：支持 `提醒我10分钟后喝水`、`提醒我2小时后开会` 这类表达，当前为应用内计时提醒。
- 记忆直达：支持 `记住...`、`记一下...`、`帮我记住...`，会直接写入笔记。

## 后续接入鸿蒙云智能体

接口搭好后，主要修改：

- `entry/src/main/ets/services/HarmonyAgentService.ets`

需要填充或通过设置页保存：

- `endpoint`
- `token`
- `agentId`
- 请求/响应字段映射

当前预留请求结构：

```json
{
  "agentId": "",
  "message": "用户输入",
  "history": [
    {
      "role": "user",
      "content": "历史消息"
    }
  ],
  "localContext": [
    {
      "id": "entry_xxx",
      "summary": "检索到的笔记摘要",
      "score": 0.8
    }
  ]
}
```

当前兼容响应字段：`content`、`reply` 或 `text`。

## 打开方式

用 DevEco Studio 打开 `harmony/` 目录，安装缺失的 Hvigor/OpenHarmony 依赖后运行 `entry` 模块。

当前仓库本机没有鸿蒙 SDK/Hvigor 依赖解析环境，因此 CLI 无法在这里完成真机编译；代码侧已按标准 Stage 模型目录组织。
