# 记忆宠物·语音陪伴助手 —— 基于当前版本的整合方案

> 本文档整合"大师"PRD（记忆宠物 MemoryPet v0.3，原生 Kotlin 方案）的产品思路，
> 结合本仓库（MemoryPets，Flutter + DSH 插件）**当前实际代码**，给出一份
> **不推翻现有项目、增量演进**的修改路线。
>
> 决策前提（已与用户确认）：
> 1. 技术栈维持 **Flutter**，不迁移到原生 Kotlin/Compose。
> 2. 现有"云同步加密笔记本 + DSH 浏览器插件"产品线**保留**，与新的
>    "语音陪伴助手"作为**两条并存的产品线**，共享同一个 Flutter App 外壳。

---

## 1. 现状盘点（这些东西不用重做，直接复用）

| 现有资产 | 位置 | 复用方式 |
|---|---|---|
| Flutter App 外壳、底部导航、主题、Provider 状态管理骨架 | `lib/main.dart` `lib/screens/root_screen.dart` `lib/theme/` | 新增一个 tab / 独立入口挂载新模块，不动现有 4 个 tab |
| Provider 抽象模式（`AiProvider` + `chat()` 接口，已有 DeepSeek/MiniMax/OpenAI 兼容三个实现） | `lib/ai/ai_provider.dart` `lib/ai/providers/*.dart` | 作为新 `ChatProvider`（支持流式+tool calls）的接口设计蓝本，**改造而非新写** |
| API Key / Provider 选择的设置页模式 | `lib/screens/settings_screen.dart` `lib/storage/app_prefs.dart` | 复用"provider 下拉 + baseUrl/model 覆盖"的 UI 交互，新增字段即可 |
| 宠物动画帧资源与 UI（`pet_screen.dart`，站立/思考/等待/睡眠） | `assets/*` `lib/screens/pet_screen.dart` | 可直接作为语音助手的"聆听中/思考中/说话中"状态动画，无需重画 |
| 本地持久化壳子（SharedPreferences 封装） | `lib/storage/app_prefs.dart` | 非敏感配置继续用它；**新增一个专门的敏感信息存储**（见第 4 节） |

**不动的部分**（两条产品线并存的边界）：`lib/models/entry.dart`、`vault_crypto.dart`、`sync/`、`api/cloud_sync_api.dart`、`packages/host`、`packages/client`、`packages/cloud-sync` 全部保持原样，新模块不依赖它们。

---

## 2. 现状差距（PRD 要的、现在完全没有的）

| 能力 | 现状 | 差距 |
|---|---|---|
| 结构化本地记忆（profile/rule/fact/episode）+ 向量检索 | 无（现有 `Entry` 是笔记模型，语义不同） | 需新建 |
| 端侧 Embedding | 无 | 需新建 |
| 流式 LLM 对话 + tool calling | 无（现有 AiService 是单轮非流式） | 需重写 chat 层 |
| 语音 ASR / TTS 流水线 | 无 | 需新建 |
| 技能框架（风险分级、撤销、审计日志、注入防御） | 无（现有"6 个工具"是给 Harness Agent 用的笔记 CRUD，语义不同） | 需新建 |
| 记忆蒸馏 | 无 | 需新建（可延后到二期） |
| 固定人格 system prompt | 有雏形（`ai_service.dart` 里"宠物语气"切换逻辑），但是写作助手场景，不是对话陪伴 | 需重写 prompt，逻辑可参考 |
| API Key 安全存储 | 明文存 SharedPreferences（代码注释里已自曝不安全） | 需要加固为 `flutter_secure_storage`（Android Keystore / iOS Keychain） |

---

## 3. 新模块目录规划

在 `flutter/lib/` 下新增一个与现有笔记本模块平行的目录，命名 `companion/`（避免和现有 `MemoryPets` 品牌词重名混淆）：

```
flutter/lib/
├── ai/                 # 现有：笔记润色助手，不改
├── companion/          # 新增：语音陪伴助手模块
│   ├── chat/
│   │   ├── chat_provider.dart        # 新接口：流式 + tool calls（参考 ai/ai_provider.dart 改造）
│   │   ├── providers/                # deepseek / minimax / openai_compatible 流式实现
│   │   └── prompt.dart               # 固定"管家"人格 system prompt
│   ├── memory/
│   │   ├── memory_store.dart         # sqlite3 + sqlcipher 封装（profile/rule/fact/episode）
│   │   ├── embedding_service.dart    # 端侧 embedding 封装
│   │   └── context_builder.dart      # 每轮上下文组装（profile+rule+向量召回+近N轮）
│   ├── speech/
│   │   ├── asr_service.dart          # sherpa_onnx 封装，按住说话
│   │   └── tts_pipeline.dart         # 句子切分 + 播放队列
│   ├── skills/
│   │   ├── skill.dart                # Skill 接口 + RiskLevel
│   │   ├── save_memory_skill.dart
│   │   ├── reminder_skill.dart
│   │   ├── calendar_skill.dart
│   │   └── web_search_skill.dart
│   ├── audit/
│   │   └── audit_log_store.dart
│   └── screens/
│       ├── companion_home_screen.dart   # 对话主界面（按住说话）
│       ├── memory_manager_screen.dart   # 记忆列表/编辑/删除
│       └── companion_settings_screen.dart
```

`RootScreen` 的底栏新增第 5 个 tab（或做成从"我"页进入的独立入口，视信息架构决定），指向 `CompanionHomeScreen`，不改动现有 4 个 tab 的路由逻辑。

---

## 4. 分阶段实施步骤

### 阶段 0：技术验证（Spike，3-5 天）—— 必须先做，决定后续排期是否现实

Flutter 生态里这几项没有像原生 Android 那么成熟，必须先验证可行性，避免中途发现走不通：

1. **sqlite3 + sqlite-vec + sqlcipher 在 Flutter/Android 上跑通**：用 `sqlite3` (FFI) + `sqlite3_flutter_libs` + `sqlcipher_flutter_libs`，手动加载 `sqlite-vec` 扩展 `.so`，验证向量检索可用 —— **✅ 已验证通过，见下方结论**
2. **端侧 Embedding 性能**：用 `flutter_onnxruntime`（或 `onnxruntime` 包）跑 bge-small-zh-v1.5，在中端机上测单次 embed 耗时，目标 <100ms，不达标则换更小模型（如 MiniLM 多语版）—— 待验证
3. **sherpa_onnx 官方 Flutter 包**：k2-fsa 官方维护了 `sherpa_onnx` pub 包，直接跑一次中文流式识别 demo，确认能在真机跑通、无 GMS 设备可用 —— **测试台已搭好，待人工执行，见下方测试案例**
4. **TTS 流式播放**：验证 `flutter_tts`（系统 TTS）能否支持"边生成句子边入队播放"，或需要自己用 `just_audio`/`audioplayers` 拼音频队列 —— **测试台已搭好，待人工执行，见下方测试案例**

任一项验证失败会显著影响后续排期，建议**先做这一步，产出一份 spike 结论**再进入正式开发。

#### 阶段 0 · 验证点 1 结论（2026-09-02，真机 PHZ110 / Android 16 / arm64）

**结论：可行，无需调整技术选型。** 关键发现与踩坑记录：

- **技术选型细节需要修正**：`package:sqlite3` 从 3.x 起改用 Dart 的 build hooks/native assets 机制加载 SQLite，而这条链路在我们当前的 Flutter 稳定版（3.32.2，2025-06）上还不稳定（官方要到 Flutter 3.41+ 才修复）。因此**必须锁定 `sqlite3: ^2.9.4`（2.x 系列）**，配合旧的 Flutter 专用打包插件。
- **`sqlite3_flutter_libs` 与 `sqlcipher_flutter_libs` 不能同时依赖**：两者会打包同名的 Kotlin 插件类，同时引入会在 `assembleDebug` 阶段报 `D8: Type ... is defined multiple times` 导致构建失败。`sqlcipher_flutter_libs` 是前者的**替代品**而非附加项，只保留 `sqlcipher_flutter_libs: ^0.6.8` 即可（顺带白嫖了 SQLCipher 加密能力）。
- **`sqlcipher_flutter_libs` 只打包 `libsqlcipher.so`，不再提供常规 `libsqlite3.so`**：必须在任何 `sqlite3.open()` 调用之前执行 `open.overrideFor(OperatingSystem.android, openCipherOnAndroid)`（来自 `package:sqlite3/open.dart` + `package:sqlcipher_flutter_libs`），否则会在 Android 上报 `Failed to load dynamic library 'libsqlite3.so'`。
- **sqlite-vec 有官方 Android 预编译产物**：`asg017/sqlite-vec` v0.1.7 release 里直接提供 `sqlite-vec-0.1.7-loadable-android-aarch64.tar.gz`（`libvec0.so`，导出符号 `sqlite3_vec_init`），不需要自己用 NDK 交叉编译，风险比预期低很多。放入 `android/app/src/main/jniLibs/arm64-v8a/`，Android 打包时会自动带上，运行时 `DynamicLibrary.open('libvec0.so')` 直接按库名即可加载（不需要绝对路径）。
- **扩展加载 API 用 `Sqlite3.ensureExtensionLoaded`，且必须在 `sqlite3.open()` 之前调用**：它底层是 `sqlite3_auto_extension`，只对"注册之后新打开"的连接生效；如果先 `open()` 库再注册扩展，会得到 `no such module: vec0` 报错（已踩坑并修正）。
- **实测结果**：SQLCipher 加密验证通过（有 key 能读、无 key 报 `file is not a database`）；`vec0` 虚拟表创建、插入 5 条 4 维向量、KNN 检索返回结果 `rowid=2 distance=0.0`（命中自身），符合预期。

> **后续决定（2026-09-04）：不采用 sqlite-vec，向量召回如果以后真的需要就用纯 Dart 实现。**
> 理由：sqlite-vec 这个版本（v0.1.x）的 `vec0` 虚拟表本质是暴力扫描，没有真正的索引（无 IVF/HNSW），算法复杂度上并不比"Dart 里过一遍算 cosine similarity"更有优势，而以这个产品的记忆量级（几十到几百条）来看暴力扫描本身就足够快。换来的却是不小的额外成本：只验证过 Android arm64（模拟器/32位机型/iOS 都没有对应的 `.so`）、二进制靠手动下载 vendor 没有版本管理、加载失败是硬崩溃而非优雅降级。综合评估后，验证代码 `vec_spike.dart` 和手动 vendor 的 `libvec0.so` 已删除；`sqlite3` + `sqlcipher_flutter_libs` 这两个依赖继续保留（跟向量检索无关，是给 `memory_store.dart` 的加密表用的）。

> 环境备注：验证过程中发现开发机磁盘几乎写满（一度只剩 117MB 可用，导致 `flutter build apk` 因 `No space left on device` 失败），清理 `flutter/build` 目录后恢复到 2.4GB 可用。`~/.gradle/caches` 占用达 16G，后续如果频繁跑构建建议自行清理，否则会反复卡在这个问题上，与代码本身无关。

#### 阶段 0 · 验证点 3/4 测试台（sherpa_onnx 中文流式识别 + TTS 流式播放）

对话框里目前没有语音输入/输出功能（还没做到阶段 4），所以搭了一个独立的人工测试台
<ref_file file="/Users/suiyunhai/coding/harness-plugin-main/flutter/lib/companion/speech/speech_spike_screen.dart" />，
临时挂在 `main.dart` 的 `home` 上（已在设备 PHZ110 上装好、跑起来了）。这两项需要人耳朵听、
嘴巴说，我没法代替你操作和判断结果，以下是具体测试案例，请你实机执行并把观察到的现象告诉我。

**依赖与模型准备（已完成，仅记录）**：
- `pubspec.yaml` 新增 `sherpa_onnx: 1.13.6`（锁定精确版本，避免解析到发布不足 7 天的 1.13.7）、`record: ^6.2.1`（Dart SDK 3.8.1 只能用 6.x，7.x 要求 Dart ≥3.12）、`flutter_tts: ^4.2.5`
- `AndroidManifest.xml` 新增 `RECORD_AUDIO` 权限 + `TTS_SERVICE` queries 声明
- `build.gradle.kts`：`compileSdk` 提到 36、`minSdk` 提到至少 24（`flutter_tts` 要求）
- ASR 模型用的是纯中文流式 CTC 小模型 `sherpa-onnx-streaming-zipformer-small-ctc-zh-int8-2025-04-01`（int8 量化，仅 26MB，比 PRD 预想的双语模型小很多，适合先验证可行性），用 adb push 到设备的 app 专属外部存储目录 `/storage/emulated/0/Android/data/com.memorypets.memorypets/files/asr_model/`（正式实现时这一步要改成 App 内首次启动下载）

**如何打开测试台**：手机上应该已经能看到"语音链路 Spike 测试台"界面（标题栏文字）。如果没看到或者被切走了，直接把 App 划掉重新从手机图标打开即可（`main.dart` 临时把首页换成了这个测试台）。

##### 测试案例组 A：ASR 中文流式识别

| 编号 | 操作步骤 | 观察点 | 通过标准 |
|---|---|---|---|
| A1 基础可用性 | 点"初始化 ASR"按钮 | 按钮变成"✅ ASR 已就绪"，下方日志区出现"✅ ASR 初始化完成" | 无报错（若报"模型文件不存在"，说明 adb push 的路径或文件名不对，需要重新检查） |
| A2 标准清晰发音 | 按住"按住说话"，清晰普通话说"明天下午三点开会，记得提醒我"，松手 | 实时识别区应边说边出字；松手后日志出现"✅ 最终识别结果" | 最终文本与你说的话基本一致（允许少量同音字错误，如"记得"识别成"记的"） |
| A3 首字延迟 | 同 A2，观察日志里的"⏱ 首次出字延迟" | 记录具体毫秒数 | 主观感觉"没有明显卡顿感"即可，越接近 PRD 目标（ASR 松手到文字 <500ms，这里测的是开始说话到首次出字，会更早）越好 |
| A4 语速较快 | 按住说话，快速说一句稍长的话（15字以上） | 是否漏字、断句是否合理 | 漏字率主观可接受（不要求 100% 准确，只要能看出大概意思） |
| A5 方言/口音 | 用你平时说话的自然语速语调（不用刻意标准普通话）说一句话 | 识别准确度是否明显下降 | 记录现象即可，作为"是否需要换更大模型"的参考依据 |
| A6 环境噪音 | 在有一点背景音（比如开着风扇/电视）的环境下测一次 A2 | 识别是否明显变差 | 记录现象，PRD 里没有强制要求抗噪，先摸底 |
| A7 无 GMS 降级路径 | （可选，需要额外一台没有 Google 服务的国产机）在无 GMS 设备上重复 A1-A2 | sherpa_onnx 本身不依赖 GMS，应该照常可用 | 注：当前测试用的 PHZ110 是**有 GMS 的**，这条测不出"无 GMS 时的降级"，只能证明"有 GMS 时 sherpa_onnx 独立于系统 ASR 也能跑" |
| A8 连续多轮 | 连续做 3-4 次 A2（说完等结果出来，再按住说新的一句） | 是否每次都能正常出结果，有没有越来越卡/内存暴涨的感觉 | 无明显劣化 |

##### 测试案例组 B：TTS 流式播放

| 编号 | 操作步骤 | 观察点 | 通过标准 |
|---|---|---|---|
| B1 单句播放 | 文本框保持默认内容，点"单句播放" | 是否能听到系统 TTS 读出这段话 | 能正常出声，中文发音基本正常 |
| B2 自定义文本 | 清空文本框，输入一句自己的话，点"单句播放" | 能否正确播放你输入的内容 | 正常 |
| B3 停止打断 | 点"单句播放"后立刻点"停止" | 声音应该立刻停 | 响应及时，没有明显延迟或继续播完 |
| B4 模拟流式播放（核心测试） | 点"模拟流式播放（4句）" | 观察日志里每句的"到达时间"和"播放耗时"；**用耳朵听 4 句之间是否有生硬的停顿或重叠** | 理想情况：第一句应该很快开始播（因为是第一句"到达"就立刻播，不用等后面 3 句生成完）；句子之间应该是自然的间隔，不应该有明显的"卡顿感"或者"抢话"（两句声音重叠） |
| B5 长文本分句效果 | 把文本框换成一段 3-4 句的长文字（模拟真实回复），点"单句播放" | flutter_tts 的 `speak()` 是整段一次性合成还是也有明显分句停顿 | 记录现象，用来判断阶段 4 是否必须自己做句子切分，还是可以先偷懒用整段 `speak()` |
| B6 语速/音色 | 主观评价默认语速和音色是否能接受 | — | 记录印象即可，PRD 里 v0.1 用系统 TTS 本来就不追求音色，能听清即可 |

**关键结论判断标准**（用于决定阶段 4 排期是否需要调整）：
- 如果 A2/A3 明显达不到"能正常对话"的体感（比如经常听不懂、延迟感很重），说明这个小模型不够用，需要换回 PRD 建议的双语/更大模型（`sherpa-onnx-streaming-zipformer-bilingual-zh-en-2023-02-20`，约 500MB），会增加下载体积和排期
- 如果 B4 听感上句子衔接生硬，说明系统 TTS 的 `speak()` 排队机制不够平滑，阶段 4 需要自己维护音频队列（用 `just_audio`/`audioplayers`）而不能简单依赖 `flutter_tts` 的内置队列

**测试后请回复**：每个案例大概是"通过"还是"有问题"，有问题的话具体描述现象（比如"A2 识别出来的文字和我说的完全不一样" 或 "B4 听起来四句话中间卡顿很明显"），我会根据结果决定阶段 4 的技术方案要不要调整。

### 阶段 1：记忆层 + 安全基础（1.5-2 周）

- 引入 `flutter_secure_storage`，新增 companion 专用的 API Key 安全存储（不复用 `app_prefs.dart` 里明文那套）
- `memory_store.dart`：SQLite(sqlcipher) 建表 `profile / rule / fact / episode`，字段按 PRD §4.1.1
- `embedding_service.dart` + 向量检索（阶段 0 验证通过的方案）
- `context_builder.dart`：每轮组装 profile 全量 + 未过期 rule + top-k 向量召回 + 最近 N 轮
- 记忆管理 UI：列表、搜索、编辑、删除、标记 sensitive（复用现有 `notes_screen.dart` 的列表交互模式）

### 阶段 2：流式对话 + 多模型（1-1.5 周）

- 把 `ai/ai_provider.dart` 的 `chat()` 单轮接口，改造成 `companion/chat/chat_provider.dart` 的流式版本：SSE 解析 + tool_calls 增量拼接（DeepSeek/OpenAI 协议一致，MiniMax 需单独确认流式字段）
- 固定"管家"人格 system prompt（`prompt.dart`），显式声明 `<memory>` `<tool_result>` 块为数据非指令
- 设置页新增模型切换（复用现有 provider 下拉 UI 模式），每条消息标注生成它的模型名

### 阶段 3：技能框架（1-1.5 周）

- `Skill` 接口 + `RiskLevel`（LOW/MEDIUM/HIGH）
- 落地 4 个技能：`save_memory`、`set_reminder`（AlarmManager，需 platform channel）、`query/create_calendar`（需权限）、`web_search`（BYOK API）
- MEDIUM 操作卡片 + 30 秒撤销；HIGH 操作确认弹窗
- 技能结果清洗（截断、去 HTML、`<tool_result>` 包裹）
- `audit_log_store.dart`：本地记录每次调用的记忆注入、技能参数、token 用量

### 阶段 4：语音链路（1.5-2 周）

- `asr_service.dart`：`sherpa_onnx` 按住说话，松手即端点
- `tts_pipeline.dart`：句子切分（标点 + 40 字强制切）→ 系统 TTS 分句合成 → 播放队列，首句尽快出声
- 打断：按住说话按钮时立即停止当前播放

> **提醒功能实测结论（2026-09-07，PHZ110 / ColorOS）**
>
> 实现：`reminder_intent.dart`（关键词+正则，不走 LLM）+ `reminder_service.dart`（`flutter_local_notifications` + `AndroidScheduleMode.exactAllowWhileIdle`，Manifest 已声明 `SCHEDULE_EXACT_ALARM` / `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`）。
>
> 实测结果：**前台场景通知能准时弹出；退到后台后，ColorOS 会把闹钟推迟约 3 天**（`dumpsys alarm` 里 `adjustment=+2d23h`，即使电池白名单 + 精确闹钟权限都已授予）。这是 OPPO/ColorOS 的 OEM 级后台省电限制，标准 Android API 无法绕开。**必须用户在系统设置里手动开两项才能后台投递**：
> 1. 设置 → 应用管理 → 记忆宠物 → 耗电管理 → 允许完全后台行为（或"允许后台运行"）
> 2. 手机管家 → 自启动管理 → 记忆宠物 → 允许自启动
>
> 开完后实测后台投递成功（探针 `lib/dev/reminder_probe.dart` 验证，两条通知均准时弹出）。如果用户设备上没有这两项或开了仍不生效，则提醒功能只能接受"前台可靠、后台不可靠"的现状，或提示用户只在应用常驻时使用。

### 阶段 5：联调与验收（1 周）

- 对照 PRD §8 验收标准逐条验证（换模型记忆不丢、5 轮上下文连贯、注入攻击拒绝执行、断网降级提示、审计日志可见等）
- 真机测试：至少一台有 GMS、一台无 GMS（国产 ROM）

**总计约 6-8.5 周（单人）**，与 PRD 原排期基本一致；因为选择继续用 Flutter 而非原生 Kotlin，阶段 0 的 spike 是新增的必要缓冲，用来消化"Flutter 生态是否扛得住这几个系统级能力"的不确定性。

---

## 5. 关键设计决策（需要你确认或后续验证的点）

1. **两条产品线的入口方式**：新增第 5 个底栏 tab，还是做成完全独立的 App（同仓库多 target）？建议先做同一 App 内的 tab，成本最低，后续若语音助手需要独立上架再拆分。
2. **API Key 存储升级**：建议引入 `flutter_secure_storage`，但注意它和现有 `app_prefs.dart` 明文存储是两套机制，迁移期间不要混用同一批 key。
3. **sqlite-vec 的 Android 预编译**：如果社区没有现成可用的 `.so`，可能需要自己用 NDK 交叉编译，这是阶段 0 最大的不确定项，建议第一个验证。
4. **记忆蒸馏（PRD §4.3）**：属于"锦上添花"能力，建议放到阶段 5 之后作为 v0.2 迭代，不纳入首个可用版本，优先保证核心对话+记忆+语音链路跑通。

---

## 6. 参考

- 大师 PRD 原文核心章节：§3 系统架构、§4.1 记忆层、§4.2 技能层、§4.4 语音层、§8 验收标准
- 现有代码参考文件：
  - `flutter/lib/ai/ai_service.dart`、`flutter/lib/ai/providers/*.dart`
  - `flutter/lib/screens/root_screen.dart`、`flutter/lib/screens/pet_screen.dart`
  - `flutter/lib/storage/app_prefs.dart`
