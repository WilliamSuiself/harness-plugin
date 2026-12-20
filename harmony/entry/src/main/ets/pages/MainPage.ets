import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FunctionComponent, FunctionController, ButtonType } from '@kit.AgentFrameworkKit';
import { AppColors, Radius } from '../theme/AppTheme';
import { ChatBubble, RetrievedNote } from '../model/ChatModel';
import { createEntry, displayKind, Entry, EntryKind } from '../model/EntryModel';
import { vaultStore } from '../services/VaultStore';
import { appBootstrap } from '../services/AppBootstrap';
import { agentConfigStore } from '../services/AgentConfigStore';
import { localRagService } from '../services/LocalRagService';
import { formatReminderTime, parseReminder, reminderService } from '../services/ReminderService';
import { harmonyAgentService, HarmonyAgentConfig } from '../services/HarmonyAgentService';
import { intentDispatcher, AgentIntent } from '../services/IntentDispatcher';
import { PetAnimator, PetMood } from '../components/PetAnimator';

const AGENT_LOG_TAG = 0xA001;

// 小艺开放平台上"宠物笔记助手"云端 LLM 智能体的 Agent ID（FunctionComponent 专用，
// 和 agent_config.json 里端 A2A 用的 agentId 不是一回事，不要混用）。
const XIAOYI_LLM_AGENT_ID = 'agent29a509066be34e3eaff32e19b18966b9';

enum TabIndex {
  PET = 0,
  CATEGORY = 1,
  NOTES = 2,
  ME = 3
}

interface MemoryIntent {
  label: string;
  value: string;
}

@Entry
@Component
struct MainPage {
  @State private currentTab: number = TabIndex.NOTES;
  @State private entries: Entry[] = [];
  @State private categories: string[] = ['工作', '生活', '学习', '个人'];
  @State private messages: ChatBubble[] = [
    {
      role: 'system',
      text: '我是你的宠物笔记助手。可以直接聊天，也可以说“记住……”，或“提醒我10分钟后……”。'
    }
  ];
  @State private remindersText: string = '暂无提醒';
  @State private inputText: string = '';
  @State private searchText: string = '';
  @State private busy: boolean = false;
  @State private editorOpen: boolean = false;
  @State private editingId: string = '';
  @State private draftKind: EntryKind = EntryKind.NOTE;
  @State private draftLabel: string = '';
  @State private draftValue: string = '';
  @State private draftTags: string = '';
  @State private draftDueDate: string = '';
  @State private draftHint: string = '';
  @State private agentEndpoint: string = '';
  @State private agentId: string = '';
  @State private agentStatus: string = '未配置';
  @State private agentConfigOpen: boolean = false;
  @State private petMood: PetMood = PetMood.IDLE;
  @State private petMoodNonce: number = 0;
  private xiaoyiAgentController: FunctionController = new FunctionController();
  // "AI整理"功能专用：aiReviseOpen 控制第二步的小艺胶囊按钮是否已挂载，
  // aiReviseQuery 是锁定好的整理指令（含原文），aiReviseController 每次
  // 准备整理时都会重建一个全新实例——FunctionComponent 的 options 只在
  // 实例化那一刻生效，复用旧 controller 会带着上一次的 queryText 不刷新。
  @State private aiReviseOpen: boolean = false;
  @State private aiReviseQuery: string = '';
  private aiReviseController: FunctionController = new FunctionController();

  aboutToAppear(): void {
    this.bootstrap();
    reminderService.setCallback((item) => {
      this.messages = [
        ...this.messages,
        {
          role: 'system',
          text: `到时间啦，提醒你：${item.content}`
        }
      ];
      this.refreshReminderSummary();
    });
  }

  private async bootstrap(): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    await appBootstrap.ensureInit(context);
    await agentConfigStore.init(context);
    const agentConfig = await agentConfigStore.load();
    harmonyAgentService.updateConfig(agentConfig);
    this.agentEndpoint = agentConfig.endpoint;
    this.agentId = agentConfig.agentId;
    this.agentStatus = this.describeAgent(agentConfig);
    const snapshot = vaultStore.snapshot();
    this.entries = snapshot.entries;
    this.categories = snapshot.categories;
  }

  private describeAgent(config: HarmonyAgentConfig): string {
    if (!agentConfigStore.hasAgcCredentials()) {
      return '未读取到 agconnect-services.json，鉴权未启用';
    }
    if (config.endpoint && config.agentId) {
      return `已配置 endpoint / agentId，可以发起调用`;
    }
    return '已读取 AGC 凭据，请在"我"页填写 endpoint 和 agentId';
  }

  private async saveAgentConfig(): Promise<void> {
    const endpoint = this.agentEndpoint.trim();
    const agentId = this.agentId.trim();
    await agentConfigStore.save({ endpoint, agentId });
    const next = await agentConfigStore.load();
    next.endpoint = endpoint;
    next.agentId = agentId;
    harmonyAgentService.updateConfig(next);
    this.agentStatus = this.describeAgent(next);
    this.agentConfigOpen = false;
  }

  private filteredEntries(): Entry[] {
    const query = this.searchText.trim().toLowerCase();
    const sorted = [...this.entries].sort((a, b) => b.updatedAt - a.updatedAt);
    if (!query) {
      return sorted;
    }
    return sorted.filter((entry) => {
      const text = `${entry.label} ${entry.value} ${entry.tags.join(' ')}`.toLowerCase();
      return text.includes(query);
    });
  }

  private openEditor(entry?: Entry): void {
    this.editorOpen = true;
    this.editingId = entry?.id ?? '';
    this.draftKind = entry?.kind ?? EntryKind.NOTE;
    this.draftLabel = entry?.label ?? '';
    this.draftValue = entry?.value ?? '';
    this.draftTags = entry?.tags.join(', ') ?? '';
    this.draftDueDate = entry?.dueDate ?? '';
    this.draftHint = entry?.hint ?? '';
  }

  private closeEditor(): void {
    this.editorOpen = false;
    this.editingId = '';
  }

  private async saveDraft(): Promise<void> {
    const label = this.draftLabel.trim();
    if (!label) {
      return;
    }

    const tags = this.draftTags
      .split(/[，,]/)
      .map((item) => item.trim())
      .filter((item) => item.length > 0);
    const existing = this.entries.find((item) => item.id === this.editingId);
    const entry = existing ?? createEntry(label, this.draftValue, this.draftKind);
    const saved: Entry = {
      id: entry.id,
      createdAt: entry.createdAt,
      updatedAt: entry.updatedAt,
      kind: this.draftKind,
      label,
      value: this.draftValue,
      tags,
      dueDate: this.draftDueDate.trim() || undefined,
      hint: this.draftHint.trim() || undefined
    };
    const snapshot = await vaultStore.upsert(saved);
    this.entries = snapshot.entries;
    this.closeEditor();
  }

  private async deleteDraft(): Promise<void> {
    if (this.editingId.length === 0) {
      return;
    }
    const snapshot = await vaultStore.remove(this.editingId);
    this.entries = snapshot.entries;
    this.closeEditor();
  }

  /**
   * "AI整理"第一步：把当前草稿文本锁定进 queryText，换一个全新的
   * FunctionController，再挂载第二步的小艺胶囊按钮。真正拉起小艺对话框
   * 的动作必须由用户亲手点那个胶囊——FunctionController 没有程序化打开
   * 的方法，这是官方 API 的硬限制，不是漏做了判断。
   */
  private prepareAiRevise(): void {
    const content = this.draftValue.trim();
    if (content.length === 0) {
      return;
    }
    this.aiReviseQuery = this.buildReviseInstruction(content);
    this.aiReviseController = new FunctionController();
    this.aiReviseController.on('agentDialogClosed', () => {
      // 用户从小艺对话框返回——如果他在里面确认了某个版本，SaveNote
      // 端插件已经直接写了 vaultStore，这里只负责把最新快照拉回来，
      // 不代表一定保存成功，也不会帮用户关掉下面的本地草稿编辑框。
      void this.refreshEntriesAfterRevise();
    });
    this.aiReviseOpen = true;
  }

  private async refreshEntriesAfterRevise(): Promise<void> {
    const snapshot = vaultStore.snapshot();
    this.entries = snapshot.entries;
    this.aiReviseOpen = false;
  }

  private buildReviseInstruction(content: string): string {
    return '请帮我整理下面这条笔记，让它更有条理：\n' +
      '1. 保留全部事实信息，不要编造或删减内容\n' +
      '2. 修正语病、重复和口语化表达\n' +
      '3. 提炼一个简洁的标题\n' +
      '4. 整理完成后，把"原文"和"整理版"都展示给我，并简要说明改了什么\n' +
      '5. 问我要保留原文还是使用整理版\n' +
      '6. 等我确认后，调用保存笔记的工具把我选的那个版本存下来，不要重复保存两次\n\n' +
      `原文：\n${content}`;
  }

  private async sendMessage(): Promise<void> {
    const text = this.inputText.trim();
    if (!text || this.busy) {
      return;
    }
    this.inputText = '';
    this.messages = [...this.messages, { role: 'user', text }];

    this.busy = true;
    this.setMood(PetMood.THINKING);
    try {
      const retrieved = localRagService.retrieve(text, this.entries, 3);
      const reply = await harmonyAgentService.chat(text, this.messages, retrieved);
      await this.dispatchAgentReply(reply.content, reply.model, retrieved);
    } catch (error) {
      this.messages = [...this.messages, { role: 'system', text: `智能体调用失败：${error}` }];
      this.setMood(PetMood.IDLE);
    } finally {
      this.busy = false;
    }
  }

  private async dispatchAgentReply(rawText: string, model: string, retrievedNotes: RetrievedNote[]): Promise<void> {
    const intent = intentDispatcher.parse(rawText);
    if (intent.kind === 'save_note') {
      const snapshot = await vaultStore.upsert(createEntry(intent.title, intent.content, EntryKind.NOTE));
      this.entries = snapshot.entries;
      this.messages = [
        ...this.messages,
        {
          role: 'system',
          text: `✓ 已记下：${intent.content}`
        }
      ];
      this.setMood(PetMood.NOTING, 2200);
      return;
    }
    if (intent.kind === 'set_reminder') {
      const time = this.parseReminderWhen(intent.when);
      const item = reminderService.schedule(intent.content, time);
      this.messages = [
        ...this.messages,
        {
          role: 'system',
          text: `✓ ${formatReminderTime(item.when)}提醒你：${intent.content}`
        }
      ];
      this.refreshReminderSummary();
      this.setMood(PetMood.REMINDER_SET, 2400);
      return;
    }
    // chat
    this.messages = [
      ...this.messages,
      {
        role: 'assistant',
        text: intent.reply,
        model,
        retrievedNotes: retrievedNotes
      }
    ];
    this.setMood(PetMood.IDLE);
  }

  private parseReminderWhen(when: string): number {
    const match = when.match(/(?:(\d{1,2})-(\d{1,2})\s+)?([01]?\d|2[0-3])[:：]([0-5]\d)/);
    if (!match) {
      return Date.now() + 60_000;
    }
    const monthOffset = match[1] && match[2] ? Number(match[1]) - 1 : -1;
    const day = match[1] && match[2] ? Number(match[2]) : -1;
    const hour = Number(match[3]);
    const minute = Number(match[4]);
    const now = new Date();
    let year = now.getFullYear();
    let month = now.getMonth();
    if (monthOffset >= 0 && day > 0) {
      month = monthOffset;
    }
    const target = new Date(year, month, day > 0 ? day : now.getDate(),
      hour, minute, 0, 0);
    if (target.getTime() <= now.getTime()) {
      target.setDate(target.getDate() + 1);
    }
    return target.getTime();
  }

  private parseMemory(text: string): MemoryIntent | undefined {
    const match = text.match(/^(记住|记一下|帮我记住)(.+)$/);
    if (!match || match.length < 3) {
      return undefined;
    }
    const value = match[2].trim();
    if (!value) {
      return undefined;
    }
    const intent: MemoryIntent = {
      label: value.length > 18 ? value.substring(0, 18) : value,
      value
    };
    return intent;
  }

  private refreshReminderSummary(): void {
    const active = reminderService.all().filter((item) => !item.done);
    this.remindersText = active.length > 0 ? `${active.length} 个提醒待触发` : '暂无提醒';
  }

  private openXiaoYiGuide(): void {
    const guide = '当前已实现端插件 AgentExtensionAbility。\n\n' +
      '使用方式：\n' +
      '1. 在系统小艺 App 或小艺对话框里\n' +
      '2. 搜索"宠物笔记助手"\n' +
      '3. 直接说"帮我记住今天小白吃饭了"\n\n' +
      '智能体会通过 A2A 协议调用本 App 的 MemoryPetsAgentAbility，' +
      '自动写入本地 vault。';
    this.messages = [
      ...this.messages,
      { role: 'system', text: guide }
    ];
    this.setMood(PetMood.IDLE);
  }

  private setMood(mood: PetMood, holdMs: number = 0): void {
    this.petMood = mood;
    this.petMoodNonce += 1;
    if (holdMs > 0) {
      const captured = this.petMoodNonce;
      setTimeout(() => {
        if (this.petMoodNonce === captured && this.petMood !== PetMood.IDLE) {
          this.petMood = PetMood.IDLE;
          this.petMoodNonce += 1;
        }
      }, holdMs);
    }
  }

  build() {
    Stack() {
      Column() {
        if (this.currentTab === TabIndex.PET) {
          this.PetPage()
        } else if (this.currentTab === TabIndex.CATEGORY) {
          this.CategoryPage()
        } else if (this.currentTab === TabIndex.NOTES) {
          this.NotesPage()
        } else {
          this.MePage()
        }
        this.BottomNav()
      }
      .width('100%')
      .height('100%')
      .backgroundColor(AppColors.background)

      if (this.editorOpen) {
        this.EditorPage()
      }
    }
  }

  @Builder
  private Header(title: string, subtitle?: string) {
    Column() {
      Row() {
        Text(title)
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor(AppColors.text)
        Blank()
        Row() {
          PetAnimator({ mood: this.petMood })
        }
        .width(18)
        .height(18)
        .margin({ left: 6 })
      }
      .width('100%')
      if (subtitle) {
        Text(subtitle)
          .fontSize(13)
          .fontColor(AppColors.muted)
          .margin({ top: 4 })
      }
    }
    .padding({ left: 20, right: 20, top: 18, bottom: 8 })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  private PetPage() {
    Column() {
      Stack() {
        this.Header('狗狗', '宠物对话、记忆、本地 RAG 和提醒')
        Row() {
          Blank()
          FunctionComponent({
            agentId: XIAOYI_LLM_AGENT_ID,
            onError: (err: BusinessError) => {
              hilog.error(AGENT_LOG_TAG, 'AgentKit',
                'launch agent failed: %{public}s', JSON.stringify(err));
            },
            options: {
              title: '小艺',
              buttonType: ButtonType.CAPSULE,
              controlSize: ControlSize.SMALL
            },
            controller: this.xiaoyiAgentController
          })
            .margin({ right: 16 })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignContent(Alignment.Center)
      Row() {
        Row() {
          PetAnimator({ mood: this.petMood })
        }
        .width(86)
        .height(86)
        Column() {
          Text('今天也在帮你守着笔记')
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor(AppColors.text)
          Text('聊天、记事、提醒都可以直接告诉我')
            .fontSize(13)
            .fontColor(AppColors.muted)
            .margin({ top: 6 })
        }
        .layoutWeight(1)
        .margin({ left: 12 })
      }
      .padding(14)
      .margin({ left: 16, right: 16, top: 4, bottom: 8 })
      .backgroundColor(AppColors.surface)
      .borderRadius(Radius.card)
      Scroll() {
        Column() {
          ForEach(this.messages, (item: ChatBubble, index: number) => {
            this.ChatBubbleView(item, index)
          }, (_item: ChatBubble, index: number) => `${index}`)
          if (this.busy) {
            Row() {
              Row() {
                PetAnimator({ mood: PetMood.CHECKING })
              }
              .width(30)
              .height(30)
              Text('正在想...')
                .fontSize(13)
                .fontColor(AppColors.muted)
                .margin({ left: 8 })
            }
            .width('100%')
            .padding({ left: 20, right: 20, top: 8, bottom: 8 })
          }
        }
      }
      .layoutWeight(1)
      this.ChatInput()
    }
    .layoutWeight(1)
  }

  @Builder
  private ChatBubbleView(item: ChatBubble, index: number) {
    Column() {
      Row() {
        if (item.role === 'user') {
          Blank()
        }
        Column() {
          if (item.role !== 'user') {
            this.BubblePet(item)
          }
          Text(item.text)
            .fontSize(15)
            .fontColor(AppColors.text)
            .lineHeight(22)
          if (item.model) {
            Text(this.modelLine(item))
              .fontSize(11)
              .fontColor(AppColors.muted)
              .margin({ top: 6 })
          }
        }
        .padding({ left: 12, right: 12, top: 9, bottom: 9 })
        .borderRadius(14)
        .backgroundColor(this.bubbleColor(item.role))
        .constraintSize({ maxWidth: 290 })
        if (item.role !== 'user') {
          Blank()
        }
      }
      .width('100%')
    }
    .padding({ left: 14, right: 14, top: index === 0 ? 8 : 4, bottom: 4 })
  }

  @Builder
  private BubblePet(item: ChatBubble) {
    Row() {
      PetAnimator({ mood: this.bubbleMood(item) })
    }
    .width(34)
    .height(34)
    .margin({ bottom: 6 })
  }

  private bubbleMood(item: ChatBubble): PetMood {
    if (item.role === 'assistant') {
      return PetMood.IDLE;
    }
    if (item.text.startsWith('已记住')) {
      return PetMood.NOTING;
    }
    if (item.text.includes('提醒你')) {
      return PetMood.REMINDER_SET;
    }
    if (item.text.includes('到时间啦')) {
      return PetMood.NOTIFIED;
    }
    return PetMood.READING;
  }

  private modelLine(item: ChatBubble): string {
    const count = item.retrievedNotes?.length ?? 0;
    return count > 0 ? `${item.model} · 本轮检索到 ${count} 条笔记` : item.model ?? '';
  }

  private bubbleColor(role: string): string {
    if (role === 'user') {
      return AppColors.userBubble;
    }
    if (role === 'system') {
      return AppColors.systemBubble;
    }
    return AppColors.assistantBubble;
  }

  @Builder
  private ChatInput() {
    Row() {
      TextInput({ placeholder: '说点什么，或试试“提醒我10分钟后喝水”', text: this.inputText })
        .onChange((value: string) => {
          this.inputText = value;
        })
        .layoutWeight(1)
        .height(44)
        .borderRadius(Radius.input)
        .backgroundColor(AppColors.surface)
      Button('发送')
        .height(44)
        .margin({ left: 8 })
        .backgroundColor(AppColors.primary)
        .fontColor(Color.White)
        .onClick(() => this.sendMessage())
    }
    .padding({ left: 12, right: 12, top: 8, bottom: 12 })
    .backgroundColor(AppColors.background)
  }

  @Builder
  private NotesPage() {
    Column() {
      Row() {
        Column() {
          Text('笔记')
            .fontSize(34)
            .fontWeight(FontWeight.Bold)
            .fontColor(AppColors.text)
          Text(`${this.entries.length} 条内容`)
            .fontSize(18)
            .fontColor(AppColors.muted)
            .margin({ top: 4 })
        }
        .layoutWeight(1)
        Button('+')
          .width(52)
          .height(52)
          .borderRadius(26)
          .fontSize(28)
          .backgroundColor(AppColors.primary)
          .fontColor(Color.White)
          .onClick(() => this.openEditor())
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 18, bottom: 12 })
      .alignItems(VerticalAlign.Center)
      TextInput({ placeholder: '搜索标题 / 正文 / 标签', text: this.searchText })
        .onChange((value: string) => {
          this.searchText = value;
        })
        .height(42)
        .margin({ left: 16, right: 16, bottom: 8 })
        .borderRadius(14)
        .backgroundColor(AppColors.surface)
      Scroll() {
        Column() {
          if (this.filteredEntries().length === 0) {
            this.EmptyNotes()
          } else {
            ForEach(this.filteredEntries(), (entry: Entry) => {
              this.NoteCard(entry)
            }, (entry: Entry) => entry.id)
          }
        }
        .padding({ bottom: 24 })
      }
      .layoutWeight(1)
    }
    .layoutWeight(1)
  }

  @Builder
  private EmptyNotes() {
    Column() {
      Row() {
        PetAnimator({ mood: PetMood.READING })
      }
      .width(96)
      .height(96)
      Text('还没有笔记')
        .fontSize(18)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColors.text)
        .margin({ top: 14 })
      Text('点右上角 +，或在狗狗页说“记住……”')
        .fontSize(13)
        .fontColor(AppColors.muted)
        .margin({ top: 6 })
    }
    .width('100%')
    .padding({ top: 96 })
  }

  @Builder
  private NoteCard(entry: Entry) {
    Column() {
      Row() {
        Text(displayKind(entry.kind))
          .fontSize(12)
          .fontColor(AppColors.primary)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .backgroundColor(AppColors.surfaceSoft)
          .borderRadius(Radius.pill)
        Blank()
        Text(this.formatDate(entry.updatedAt))
          .fontSize(11)
          .fontColor(AppColors.muted)
      }
      Text(entry.label)
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColors.text)
        .margin({ top: 8 })
      Text(entry.value || '无正文')
        .fontSize(13)
        .fontColor(AppColors.muted)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .lineHeight(20)
        .margin({ top: 5 })
    }
    .width('auto')
    .padding(14)
    .margin({ left: 16, right: 16, top: 8 })
    .backgroundColor(AppColors.surface)
    .borderRadius(Radius.card)
    .border({ width: 1, color: AppColors.border })
    .onClick(() => this.openEditor(entry))
  }

  private formatDate(ms: number): string {
    const date = new Date(ms);
    return `${date.getMonth() + 1}/${date.getDate()}`;
  }

  @Builder
  private CategoryPage() {
    Column() {
      this.Header('分类', '沿用 Flutter 版默认分类')
      ForEach(this.categories, (category: string) => {
        Row() {
          Text(category)
            .fontSize(16)
            .fontColor(AppColors.text)
          Blank()
          Text(`${this.entries.filter((item) => item.tags.includes(category)).length}`)
            .fontSize(13)
            .fontColor(AppColors.muted)
        }
        .padding(16)
        .margin({ left: 16, right: 16, top: 8 })
        .backgroundColor(AppColors.surface)
        .borderRadius(Radius.card)
      }, (category: string) => category)
      Blank()
    }
    .layoutWeight(1)
  }

  @Builder
  private MePage() {
    Column() {
      this.Header('我', '鸿蒙原生版迁移中')
      this.InfoCard('云智能体', this.agentStatus)
      this.AgentConfigButton()
      this.AgentConfigPanel()
      this.InfoCard('本地 RAG', '当前使用轻量关键词检索，后续可替换为鸿蒙侧向量数据库或云端 embedding。')
      this.InfoCard('提醒', this.remindersText)
      Blank()
    }
    .layoutWeight(1)
  }

  @Builder
  private AgentConfigButton() {
    Row() {
      Text(this.agentConfigOpen ? '收起智能体配置' : '配置智能体 endpoint / agentId')
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColors.text)
      Blank()
      Image($r('app.media.app_icon'))
        .width(20)
        .height(20)
        .borderRadius(8)
        .objectFit(ImageFit.Cover)
    }
    .padding(16)
    .margin({ left: 16, right: 16, top: 8 })
    .backgroundColor(AppColors.surface)
    .borderRadius(Radius.card)
    .onClick(() => {
      this.agentConfigOpen = !this.agentConfigOpen;
    })
  }

  @Builder
  private AgentConfigPanel() {
    if (this.agentConfigOpen) {
      Column() {
        TextInput({ placeholder: '智能体 endpoint (https://...)', text: this.agentEndpoint })
          .onChange((value: string) => {
            this.agentEndpoint = value;
          })
          .height(44)
          .margin({ bottom: 10 })
          .borderRadius(14)
          .backgroundColor(AppColors.surface)
        TextInput({ placeholder: '智能体 agentId', text: this.agentId })
          .onChange((value: string) => {
            this.agentId = value;
          })
          .height(44)
          .margin({ bottom: 10 })
          .borderRadius(14)
          .backgroundColor(AppColors.surface)
        Row() {
          Button('保存')
            .layoutWeight(1)
            .height(44)
            .backgroundColor(AppColors.primary)
            .fontColor(Color.White)
            .onClick(() => this.saveAgentConfig())
          Button('取消')
            .layoutWeight(1)
            .height(44)
            .margin({ left: 10 })
            .backgroundColor(AppColors.surface)
            .fontColor(AppColors.text)
            .onClick(() => {
              this.agentConfigOpen = false;
            })
        }
      }
      .padding({ left: 16, right: 16, top: 4, bottom: 4 })
    }
  }

  @Builder
  private InfoCard(title: string, content: string) {
    Column() {
      Text(title)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(AppColors.text)
      Text(content)
        .fontSize(13)
        .fontColor(AppColors.muted)
        .lineHeight(20)
        .margin({ top: 6 })
    }
    .alignItems(HorizontalAlign.Start)
    .padding(16)
    .margin({ left: 16, right: 16, top: 8 })
    .backgroundColor(AppColors.surface)
    .borderRadius(Radius.card)
  }

  @Builder
  private EditorPage() {
    Column() {
      Row() {
        Button('取消')
          .backgroundColor(Color.Transparent)
          .fontColor(AppColors.muted)
          .onClick(() => this.closeEditor())
        Blank()
        Text(this.editingId.length > 0 ? '编辑条目' : '新建条目')
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
        Blank()
        Button('保存')
          .backgroundColor(AppColors.primary)
          .fontColor(Color.White)
          .onClick(() => this.saveDraft())
      }
      .padding({ left: 12, right: 12, top: 14, bottom: 8 })
      Scroll() {
        Column() {
          Row() {
            this.KindChip(EntryKind.NOTE)
            this.KindChip(EntryKind.CREDENTIAL)
            this.KindChip(EntryKind.PROFILE)
            this.KindChip(EntryKind.WORK)
          }
          .margin({ bottom: 12 })
          TextInput({ placeholder: '标题', text: this.draftLabel })
            .onChange((value: string) => {
              this.draftLabel = value;
            })
            .height(48)
            .borderRadius(14)
            .backgroundColor(AppColors.surface)
          TextArea({ placeholder: '正文', text: this.draftValue })
            .onChange((value: string) => {
              this.draftValue = value;
            })
            .height(220)
            .margin({ top: 12 })
            .borderRadius(14)
            .backgroundColor(AppColors.surface)
          this.AiReviseSection()
          TextInput({ placeholder: '标签，用逗号分隔', text: this.draftTags })
            .onChange((value: string) => {
              this.draftTags = value;
            })
            .height(44)
            .margin({ top: 12 })
            .borderRadius(14)
            .backgroundColor(AppColors.surface)
          TextInput({ placeholder: '到期时间，放在底部弱化显示', text: this.draftDueDate })
            .onChange((value: string) => {
              this.draftDueDate = value;
            })
            .height(44)
            .margin({ top: 12 })
            .borderRadius(14)
            .backgroundColor(AppColors.surface)
          if (this.draftKind === EntryKind.CREDENTIAL) {
            TextInput({ placeholder: '凭证提示 hint', text: this.draftHint })
              .onChange((value: string) => {
                this.draftHint = value;
              })
              .height(44)
              .margin({ top: 12 })
              .borderRadius(14)
              .backgroundColor(AppColors.surface)
          }
          if (this.editingId.length > 0) {
            Button('删除')
              .width('100%')
              .height(44)
              .margin({ top: 24 })
              .backgroundColor('#FBE8E7')
              .fontColor(AppColors.danger)
              .onClick(() => this.deleteDraft())
          }
        }
        .padding({ left: 16, right: 16, bottom: 32 })
      }
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(AppColors.background)
  }

  @Builder
  private AiReviseSection() {
    Column() {
      Button(this.aiReviseOpen ? '已准备好整理指令，点下方按钮继续' : 'AI整理（语音输入不条理时试试）')
        .width('100%')
        .height(40)
        .margin({ top: 10 })
        .backgroundColor(AppColors.surfaceSoft)
        .fontColor(AppColors.primary)
        .enabled(this.draftValue.trim().length > 0)
        .onClick(() => this.prepareAiRevise())
      if (this.aiReviseOpen) {
        Row() {
          FunctionComponent({
            agentId: XIAOYI_LLM_AGENT_ID,
            onError: (err: BusinessError) => {
              hilog.error(AGENT_LOG_TAG, 'AgentKit',
                'launch AI revise agent failed: %{public}s', JSON.stringify(err));
              this.aiReviseOpen = false;
            },
            options: {
              title: '点击开始整理 →',
              buttonType: ButtonType.CAPSULE,
              queryText: this.aiReviseQuery
            },
            controller: this.aiReviseController
          })
        }
        .width('100%')
        .margin({ top: 8 })
        .justifyContent(FlexAlign.Center)
        Text('在小艺里点发送，确认保留原文还是整理版后会自动帮你保存；回到这里列表会自动刷新。')
          .fontSize(11)
          .fontColor(AppColors.muted)
          .margin({ top: 6 })
      }
    }
  }

  @Builder
  private KindChip(kind: EntryKind) {
    Text(displayKind(kind))
      .fontSize(13)
      .fontColor(this.draftKind === kind ? Color.White : AppColors.text)
      .padding({ left: 12, right: 12, top: 7, bottom: 7 })
      .margin({ right: 8 })
      .backgroundColor(this.draftKind === kind ? AppColors.primary : AppColors.surface)
      .borderRadius(Radius.pill)
      .onClick(() => {
        this.draftKind = kind;
      })
  }

  @Builder
  private BottomNav() {
    Row() {
      this.NavItem(TabIndex.PET, '狗狗')
      this.NavItem(TabIndex.CATEGORY, '分类')
      this.NavItem(TabIndex.NOTES, '笔记')
      this.NavItem(TabIndex.ME, '我')
    }
    .width('100%')
    .height(86)
    .padding({ left: 8, right: 8, top: 8, bottom: 18 })
    .backgroundColor(AppColors.surface)
  }

  @Builder
  private NavItem(index: number, label: string) {
    Row() {
      Blank()
      Text(label)
        .fontSize(13)
        .fontWeight(this.currentTab === index ? FontWeight.Bold : FontWeight.Regular)
        .fontColor(this.currentTab === index ? Color.White : AppColors.muted)
        .padding({ left: 16, right: 16, top: 8, bottom: 8 })
        .backgroundColor(this.currentTab === index ? AppColors.text : Color.Transparent)
        .borderRadius(Radius.pill)
      Blank()
    }
    .layoutWeight(1)
    .height(60)
    .onClick(() => {
      this.currentTab = index;
    })
  }
}
