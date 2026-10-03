import { ChatBubble } from '../model/ChatModel';
import { createEntry, EntryKind } from '../model/EntryModel';
import { vaultStore } from './VaultStore';
import { reminderService } from './ReminderService';

export type AgentIntent =
  | { kind: 'save_note'; title: string; content: string }
  | { kind: 'set_reminder'; when: string; content: string }
  | { kind: 'chat'; reply: string };

export interface IntentDispatchResult {
  intent: AgentIntent;
  bubble: ChatBubble;
  executed: boolean;
}

const TIME_PATTERN = /^([01]?\d|2[0-3]):([0-5]\d)$/;

export class IntentDispatcher {
  parse(rawText: string): AgentIntent {
    const text = (rawText ?? '').trim();
    const json = this.extractJson(text);
    if (!json) {
      return { kind: 'chat', reply: text.length > 0 ? text : '（智能体无回复）' };
    }
    const intent = (json['intent'] ?? json['Intent']) as string | undefined;
    if (intent === 'save_note') {
      const titleRaw = (json['title'] ?? json['Title']) as string | undefined;
      const contentRaw = (json['content'] ?? json['Content']) as string | undefined;
      const title = (titleRaw ?? '').toString().trim();
      const content = (contentRaw ?? '').toString().trim();
      if (title.length === 0 && content.length === 0) {
        return { kind: 'chat', reply: '云端未能提取笔记内容' };
      }
      return {
        kind: 'save_note',
        title: title || (content.length > 18 ? content.substring(0, 18) : content),
        content: content || title
      };
    }
    if (intent === 'set_reminder') {
      const whenRaw = (json['when'] ?? json['When']) as string | undefined;
      const contentRaw = (json['content'] ?? json['Content']) as string | undefined;
      const when = (whenRaw ?? '').toString().trim();
      const content = (contentRaw ?? '').toString().trim();
      if (!TIME_PATTERN.test(when) || content.length === 0) {
        return { kind: 'chat', reply: `云端返回的提醒格式异常：when=${when}, content=${content}` };
      }
      return { kind: 'set_reminder', when, content };
    }
    if (intent === 'chat') {
      const replyRaw = (json['reply'] ?? json['Reply']) as string | undefined;
      const reply = (replyRaw ?? '').toString().trim();
      return { kind: 'chat', reply: reply.length > 0 ? reply : text };
    }
    return { kind: 'chat', reply: `未识别的意图：${intent ?? 'null'}` };
  }

  private extractJson(text: string): Record<string, Object> | null {
    const fenced = text.match(/\{[\s\S]*\}/);
    const candidate = fenced ? fenced[0] : (text.startsWith('{') ? text : '');
    if (!candidate) {
      return null;
    }
    try {
      const obj = JSON.parse(candidate) as Record<string, Object>;
      return obj;
    } catch (_) {
      return null;
    }
  }
}

export const intentDispatcher = new IntentDispatcher();