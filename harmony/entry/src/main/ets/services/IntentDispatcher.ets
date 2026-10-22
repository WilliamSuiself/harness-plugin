import { ChatBubble } from '../model/ChatModel';

export interface SaveNoteIntent {
  kind: 'save_note';
  title: string;
  content: string;
}

export interface SetReminderIntent {
  kind: 'set_reminder';
  when: string;
  content: string;
}

export interface ChatIntent {
  kind: 'chat';
  reply: string;
}

export type AgentIntent = SaveNoteIntent | SetReminderIntent | ChatIntent;

export interface IntentDispatchResult {
  intent: AgentIntent;
  bubble: ChatBubble;
  executed: boolean;
}

const TIME_PATTERN: RegExp = /^([01]?\d|2[0-3]):([0-5]\d)$/;

export class IntentDispatcher {
  parse(rawText: string): AgentIntent {
    const text: string = (rawText ?? '').trim();
    const json: Record<string, string> | null = this.extractJson(text);
    if (json === null) {
      return makeChatIntent(text.length > 0 ? text : '（智能体无回复）');
    }
    const intentRaw: string = json['intent'] ?? json['Intent'] ?? '';
    const intent: string = intentRaw.trim();
    if (intent === 'save_note') {
      const title: string = (json['title'] ?? json['Title'] ?? '').trim();
      const content: string = (json['content'] ?? json['Content'] ?? '').trim();
      if (title.length === 0 && content.length === 0) {
        return makeChatIntent('云端未能提取笔记内容');
      }
      const finalTitle: string = title.length > 0 ? title : (content.length > 18 ? content.substring(0, 18) : content);
      const finalContent: string = content.length > 0 ? content : title;
      return makeSaveNoteIntent(finalTitle, finalContent);
    }
    if (intent === 'set_reminder') {
      const when: string = (json['when'] ?? json['When'] ?? '').trim();
      const content: string = (json['content'] ?? json['Content'] ?? '').trim();
      if (!TIME_PATTERN.test(when) || content.length === 0) {
        return makeChatIntent(`云端返回的提醒格式异常：when=${when}, content=${content}`);
      }
      return makeSetReminderIntent(when, content);
    }
    if (intent === 'chat') {
      const reply: string = (json['reply'] ?? json['Reply'] ?? '').trim();
      return makeChatIntent(reply.length > 0 ? reply : text);
    }
    return makeChatIntent(`未识别的意图：${intent.length > 0 ? intent : 'null'}`);
  }

  private extractJson(text: string): Record<string, string> | null {
    const fenced: RegExpMatchArray | null = text.match(/\{[\s\S]*\}/);
    const candidate: string = fenced !== null ? fenced[0] : (text.startsWith('{') ? text : '');
    if (candidate.length === 0) {
      return null;
    }
    try {
      const obj: Record<string, string> = JSON.parse(candidate) as Record<string, string>;
      return obj;
    } catch (_) {
      return null;
    }
  }
}

function makeChatIntent(reply: string): ChatIntent {
  const intent: ChatIntent = { kind: 'chat', reply: reply };
  return intent;
}

function makeSaveNoteIntent(title: string, content: string): SaveNoteIntent {
  const intent: SaveNoteIntent = { kind: 'save_note', title: title, content: content };
  return intent;
}

function makeSetReminderIntent(when: string, content: string): SetReminderIntent {
  const intent: SetReminderIntent = { kind: 'set_reminder', when: when, content: content };
  return intent;
}

export const intentDispatcher = new IntentDispatcher();
