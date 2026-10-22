import { ChatBubble, AgentReply, RetrievedNote } from '../model/ChatModel';
import { vaultStore, VaultStore } from './VaultStore';
import { reminderService, ReminderService } from './ReminderService';
import { localRagService, LocalRagService } from './LocalRagService';
import { Entry, EntryKind, createEntry } from '../model/EntryModel';

export interface HarmonyAgentConfig {
  endpoint: string;
  token: string;
  agentId: string;
  oauthClientId: string;
  oauthClientSecret: string;
  tokenEndpoint: string;
}

export const DEFAULT_HARMONY_AGENT_CONFIG: HarmonyAgentConfig = {
  endpoint: '',
  token: '',
  agentId: 'com.memorypets.suiyunhai.agent',
  oauthClientId: '',
  oauthClientSecret: '',
  tokenEndpoint: 'https://oauth-login.cloud.huawei.com/oauth2/v3/token'
};

interface DispatchResult {
  intent: string;
  payload: IntentPayload;
}

interface IntentPayload {
  title: string;
  content: string;
  when: string;
  reply: string;
}

interface ReminderParseResult {
  content: string;
  when: number;
}

interface ParsedNote {
  title: string;
  content: string;
}

export class HarmonyAgentService {
  private config: HarmonyAgentConfig = cloneConfig(DEFAULT_HARMONY_AGENT_CONFIG);
  private rag: LocalRagService = localRagService;

  updateConfig(config: HarmonyAgentConfig): void {
    this.config = mergeConfig(DEFAULT_HARMONY_AGENT_CONFIG, config);
  }

  getConfig(): HarmonyAgentConfig {
    return cloneConfig(this.config);
  }

  async chat(userMessage: string, history: ChatBubble[], retrievedNotes: RetrievedNote[]): Promise<AgentReply> {
    const trimmed = userMessage.trim();
    if (trimmed.length === 0) {
      const empty: IntentPayload = { title: '', content: '', when: '', reply: '请输入内容再发送' };
      return {
        content: wrapAsCloudJson('chat', empty),
        model: 'harmony-agent-placeholder',
        retrievedNotes
      };
    }

    const localDispatch = await this.tryLocalDispatch(trimmed);
    if (localDispatch !== null) {
      return {
        content: wrapAsCloudJson(localDispatch.intent, localDispatch.payload),
        model: 'harmony-agent-local',
        retrievedNotes
      };
    }

    const contextHint = retrievedNotes.length > 0
      ? `（我已参考 ${retrievedNotes.length} 条本地笔记）`
      : '';
    const fallback: IntentPayload = {
      title: '',
      content: '',
      when: '',
      reply: `已收到：${trimmed}${contextHint}。\n\n` +
        `💡 当前模式：端插件\n` +
        `本 App 已实现 AgentExtensionAbility，但小艺智能体平台不开放 HTTP endpoint，` +
        `无法在 App 内嵌聊天气泡里直接拿到智能体回复。\n\n` +
        `请在 App 里点底部"小艺"按钮，唤起系统小艺对话框，` +
        `在小艺里跟我说："帮我记住${trimmed}"，我会自动写入本地笔记。`
    };
    return {
      content: wrapAsCloudJson('chat', fallback),
      model: 'harmony-agent-fallback',
      retrievedNotes
    };
  }

  private async tryLocalDispatch(text: string): Promise<DispatchResult | null> {
    const noteIntent = parseSaveNoteIntent(text);
    if (noteIntent) {
      const entry: Entry = createEntry(noteIntent.title, noteIntent.content, EntryKind.NOTE);
      entry.tags = ['local-fast-path'];
      try {
        await vaultStore.upsert(entry);
        const payload: IntentPayload = {
          title: noteIntent.title,
          content: noteIntent.content,
          when: '',
          reply: ''
        };
        return { intent: 'save_note', payload };
      } catch (err) {
        const msg = err instanceof Error ? err.message : String(err);
        const failPayload: IntentPayload = {
          title: noteIntent.title,
          content: noteIntent.content,
          when: '',
          reply: `保存失败：${msg}`
        };
        return { intent: 'save_note', payload: failPayload };
      }
    }

    const reminderIntent = parseReminder(text);
    if (reminderIntent) {
      try {
        const item = reminderService.schedule(reminderIntent.content, reminderIntent.when);
        const payload: IntentPayload = {
          title: '',
          content: item.content,
          when: formatTs(item.when),
          reply: ''
        };
        return { intent: 'set_reminder', payload };
      } catch (err) {
        const msg = err instanceof Error ? err.message : String(err);
        const failPayload: IntentPayload = {
          title: '',
          content: reminderIntent.content,
          when: '',
          reply: `设置提醒失败：${msg}`
        };
        return { intent: 'set_reminder', payload: failPayload };
      }
    }

    const queryIntent = parseQueryIntent(text);
    if (queryIntent) {
      const entries = vaultStore.snapshot().entries;
      const hits = this.rag.retrieve(queryIntent, entries, 5);
      const reply = hits.length === 0
        ? '本地没有相关记录'
        : `本地命中 ${hits.length} 条：${hits.map((h) => h.summary).join('；')}`;
      const payload: IntentPayload = {
        title: '',
        content: '',
        when: '',
        reply: reply
      };
      return { intent: 'chat', payload };
    }

    return null;
  }
}

function cloneConfig(src: HarmonyAgentConfig): HarmonyAgentConfig {
  return {
    endpoint: src.endpoint,
    token: src.token,
    agentId: src.agentId,
    oauthClientId: src.oauthClientId,
    oauthClientSecret: src.oauthClientSecret,
    tokenEndpoint: src.tokenEndpoint
  };
}

function mergeConfig(base: HarmonyAgentConfig, override: HarmonyAgentConfig): HarmonyAgentConfig {
  const result: HarmonyAgentConfig = cloneConfig(base);
  if (override.endpoint !== undefined) {
    result.endpoint = override.endpoint;
  }
  if (override.token !== undefined) {
    result.token = override.token;
  }
  if (override.agentId.length > 0) {
    result.agentId = override.agentId;
  }
  if (override.oauthClientId !== undefined) {
    result.oauthClientId = override.oauthClientId;
  }
  if (override.oauthClientSecret !== undefined) {
    result.oauthClientSecret = override.oauthClientSecret;
  }
  if (override.tokenEndpoint !== undefined) {
    result.tokenEndpoint = override.tokenEndpoint;
  }
  return result;
}

function wrapAsCloudJson(intent: string, payload: IntentPayload): string {
  const envelope: Record<string, string> = buildEnvelope(intent, payload);
  return JSON.stringify(envelope);
}

function buildEnvelope(intent: string, payload: IntentPayload): Record<string, string> {
  const result: Record<string, string> = {};
  result['intent'] = intent;
  result['title'] = payload.title;
  result['content'] = payload.content;
  result['when'] = payload.when;
  result['reply'] = payload.reply;
  return result;
}

function parseSaveNoteIntent(text: string): ParsedNote | null {
  const prefixes: string[] = ['帮我记住', '帮我记一下', '记住', '记一笔：', '记一下：', '记一笔', '记一下'];
  for (let i = 0; i < prefixes.length; i++) {
    const p = prefixes[i];
    if (text.startsWith(p)) {
      const body = text.substring(p.length).trim();
      if (body.length > 0) {
        const title = body.length > 30 ? `${body.substring(0, 30)}…` : body;
        return { title, content: body };
      }
    }
  }
  return null;
}

function parseReminder(text: string): ReminderParseResult | null {
  const minuteMatch = text.match(/提醒我(\d+)\s*分钟后(.+)/);
  if (minuteMatch && minuteMatch.length >= 3) {
    const content = minuteMatch[2].trim();
    if (content.length > 0) {
      const result: ReminderParseResult = {
        content: content,
        when: Date.now() + Number(minuteMatch[1]) * 60 * 1000
      };
      return result;
    }
  }

  const hourMatch = text.match(/提醒我(\d+)\s*小时后(.+)/);
  if (hourMatch && hourMatch.length >= 3) {
    const content = hourMatch[2].trim();
    if (content.length > 0) {
      const result: ReminderParseResult = {
        content: content,
        when: Date.now() + Number(hourMatch[1]) * 60 * 60 * 1000
      };
      return result;
    }
  }

  const clockMatch = text.match(/^(.+?)提醒我(.+)$/);
  if (clockMatch && clockMatch.length >= 3) {
    const whenText = clockMatch[1].trim();
    const content = clockMatch[2].trim();
    const ts = parseClock(whenText);
    if (ts > 0 && content.length > 0) {
      const result: ReminderParseResult = {
        content: content,
        when: ts
      };
      return result;
    }
  }

  return null;
}

function parseQueryIntent(text: string): string | null {
  const prefixes: string[] = ['查一下', '查一查', '帮我找', '找一下', '查询', '上次', '最近'];
  for (let i = 0; i < prefixes.length; i++) {
    const p = prefixes[i];
    if (text.startsWith(p)) {
      return text.substring(p.length).trim();
    }
  }
  if (text.startsWith('我') && (text.includes('做过什么') || text.includes('做了什么'))) {
    return text;
  }
  return null;
}

function parseClock(text: string): number {
  const match = text.match(/(\d{1,2})[:：](\d{2})/);
  if (!match) {
    return 0;
  }
  const hour = Number(match[1]);
  const minute = Number(match[2]);
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
    return 0;
  }
  const now = new Date();
  const target = new Date(now.getFullYear(), now.getMonth(), now.getDate(), hour, minute, 0, 0);
  if (target.getTime() <= now.getTime()) {
    target.setDate(target.getDate() + 1);
  }
  return target.getTime();
}

function formatTs(ts: number): string {
  const d = new Date(ts);
  const month = `${d.getMonth() + 1}`.padStart(2, '0');
  const day = `${d.getDate()}`.padStart(2, '0');
  const hour = `${d.getHours()}`.padStart(2, '0');
  const minute = `${d.getMinutes()}`.padStart(2, '0');
  return `${month}-${day} ${hour}:${minute}`;
}

export const harmonyAgentService = new HarmonyAgentService();

export { VaultStore, ReminderService };
