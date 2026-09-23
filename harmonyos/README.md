# 记忆宠物 · 鸿蒙客户端

鸿蒙原生版"宠物管家"智能笔记本（ArkTS + ArkUI），跟现有 Flutter / Web 客户端
共享同一份 vault JSON 结构（`flutter/lib/models/vault.dart` /
`packages/host/lib/vault.mjs`）。

## 工程位置

`harmonyos/` 是独立鸿蒙 Stage 模型工程，跟 `flutter/` 和 `packages/client/` 平级，
不依赖它们；通过 JSON shape 与现有后端（packages/host + packages/cloud-sync）
保持协议兼容。

## 在 DevEco Studio 打开

1. 下载 [DevEco Studio](https://developer.huawei.com/consumer/cn/deveco-studio/) 5.0.5+
2. `File → Open → harmonyos/`
3. 等待 IDE 自动同步 `oh_modules`（第一次会装 `hvigor`、`@ohos/hypium`）
4. `Tools → Device Manager` 创建一个 Phone Emulator 或连真机
5. 点运行 ▶，首次会装到模拟器/真机上

## MVP 当前覆盖

- ✅ 启动页（Index）→ 跳 Home
- ✅ Home：分类 chip + 笔记列表 + FAB 新建
- ✅ Editor：新建/编辑笔记（笔记 / 凭证 两种类型）
- ✅ Settings：鸿蒙智能体 baseUrl + API key 配置 + deviceId
- ✅ Preferences 本地存储（明文 vault JSON，跟 Flutter 行为对齐）

## 还未做（按优先级）

1. 🐾 宠物动画帧（参照 `assets/standing/02.png~20.png` 复制一份到
   `harmonyos/app/src/main/resources/base/media/` 并在 Home 渲染 `Image`）
2. 🔎 Home 搜索框
3. 📡 真正的鸿蒙智能体连通测试（`HarmonyCloudClient.chat()` 调用）
4. 🔁 Editor 折叠次要字段（Flutter 端已采用的模式，等这边稳定后跟进）
5. 🔐 改成 Preferences 之外的 keychain / harmony secure store（apiKey 现在
   仍在 Preferences，明文。需要升级时移到 `@ohos.security.cryptoFramework`）

## 关键文件

```
harmonyos/
├── AppScope/
│   ├── app.json5                 # 应用级配置（包名 / 版本 / icon）
│   └── resources/base/element/string.json   # app_name
├── build-profile.json5           # 项目级 build
├── hvigorfile.ts                 # 项目级 hvigor 入口
├── oh-package.json5              # 工程依赖
└── app/                          # entry module（HAP）
    ├── build-profile.json5
    ├── hvigorfile.ts
    ├── oh-package.json5
    └── src/main/
        ├── module.json5          # 模块配置（abilities / permissions）
        ├── resources/base/profile/main_pages.json   # 页面清单
        └── ets/
            ├── entryability/EntryAbility.ets        # UIAbility 入口
            ├── pages/
            │   ├── Index.ets      # 启动页
            │   ├── Home.ets       # 笔记列表
            │   ├── Editor.ets     # 新建/编辑
            │   └── Settings.ets   # 配置
            ├── model/
            │   ├── Entry.ets      # 笔记条目类型 + JSON 序列化
            │   └── Vault.ets      # vault 模型 + DEFAULT_CATEGORIES
            ├── storage/
            │   ├── VaultStore.ets     # 本地 KV 持久化
            │   └── AgentConfig.ets    # 鸿蒙智能体 baseUrl / apiKey / deviceId
            └── service/
                └── HarmonyCloudClient.ets  # POST /v1/memorypets/agent 的客户端
```

## 跟 Flutter / Web 三端的契约

JSON shape 必须对齐：

```json
{
  "version": 1,
  "entries": [
    {
      "id": "entry_abc",
      "kind": "note",
      "label": "标题",
      "value": "正文",
      "tags": ["工作"],
      "dueDate": "2026-09-30",
      "hint": "ends 8a1f",
      "createdAt": 1700000000000,
      "updatedAt": 1700000000000
    }
  ],
  "categories": ["工作", "生活", "学习", "个人"]
}
```

修改任何一端时记得同步另外两端。

## 云智能体接口约定（云端团队看这里）

- Method: `POST {baseUrl}/v1/memorypets/agent`
- Headers:
  - `Content-Type: application/json`
  - `Authorization: Bearer {apiKey}`
  - `X-Device-Id: {deviceId}`
- Body: `{ "message": "<用户原话>" }`
- Response:

  ```json
  {
    "intent": "list" | "upsert" | "remove" | "reveal" | "help",
    "replyText": "中文短句（< 80 字），适合手机端直接展示",
    "candidate": {
      "label": "标题",
      "value": "正文",
      "kind": "note" | "credential" | "profile" | "work",
      "tags": ["工作"]
    }
  }
  ```

  - `intent=upsert` 时 `candidate` 可选——若返回，客户端 UI 提供"一键采纳"按钮
  - `intent=list/remove/reveal` 只用 `replyText`，操作细节由客户端基于本地 vault 执行
  - `intent=help` 是"我也不知道"——客户端引导用户换个说法
