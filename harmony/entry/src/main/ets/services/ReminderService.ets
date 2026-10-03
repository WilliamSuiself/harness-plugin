import { ReminderItem } from '../model/ChatModel';

export type ReminderCallback = (item: ReminderItem) => void;

export interface ReminderIntent {
  content: string;
  when: number;
}

export class ReminderService {
  private timers: Map<string, number> = new Map();
  private reminders: ReminderItem[] = [];
  private callback?: ReminderCallback;

  setCallback(callback: ReminderCallback): void {
    this.callback = callback;
  }

  all(): ReminderItem[] {
    return [...this.reminders];
  }

  schedule(content: string, when: number): ReminderItem {
    const item: ReminderItem = {
      id: `reminder_${Date.now()}_${Math.floor(Math.random() * 100000)}`,
      content,
      when,
      done: false
    };
    this.reminders = [...this.reminders, item].sort((a, b) => a.when - b.when);
    this.arm(item);
    return item;
  }

  private arm(item: ReminderItem): void {
    const delay = Math.max(item.when - Date.now(), 0);
    const timer = setTimeout(() => {
      item.done = true;
      this.callback?.(item);
    }, delay);
    this.timers.set(item.id, timer);
  }
}

export function parseReminder(input: string): ReminderIntent | undefined {
  const minuteMatch = input.match(/提醒我(\d+)\s*分钟后(.+)/);
  if (minuteMatch && minuteMatch.length >= 3) {
    const intent: ReminderIntent = {
      content: minuteMatch[2].trim(),
      when: Date.now() + Number(minuteMatch[1]) * 60 * 1000
    };
    return intent;
  }

  const hourMatch = input.match(/提醒我(\d+)\s*小时后(.+)/);
  if (hourMatch && hourMatch.length >= 3) {
    const intent: ReminderIntent = {
      content: hourMatch[2].trim(),
      when: Date.now() + Number(hourMatch[1]) * 60 * 60 * 1000
    };
    return intent;
  }

  return undefined;
}

export function formatReminderTime(when: number): string {
  const date = new Date(when);
  const hour = `${date.getHours()}`.padStart(2, '0');
  const minute = `${date.getMinutes()}`.padStart(2, '0');
  return `${date.getMonth() + 1}月${date.getDate()}日 ${hour}:${minute}`;
}

export const reminderService = new ReminderService();
