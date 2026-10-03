import { Entry } from './EntryModel';

export type ChatRole = 'user' | 'assistant' | 'system';

export interface RetrievedNote {
  id: string;
  summary: string;
  score: number;
}

export interface ChatBubble {
  role: ChatRole;
  text: string;
  model?: string;
  retrievedNotes?: RetrievedNote[];
}

export interface AgentReply {
  content: string;
  model: string;
  retrievedNotes: RetrievedNote[];
}

export interface ReminderItem {
  id: string;
  content: string;
  when: number;
  done: boolean;
}

export interface AppStateSnapshot {
  entries: Entry[];
  reminders: ReminderItem[];
  messages: ChatBubble[];
}
