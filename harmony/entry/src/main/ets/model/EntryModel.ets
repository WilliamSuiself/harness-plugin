export enum EntryKind {
  NOTE = 'note',
  CREDENTIAL = 'credential',
  PROFILE = 'profile',
  WORK = 'work'
}

export interface Entry {
  id: string;
  kind: EntryKind;
  label: string;
  value: string;
  tags: string[];
  dueDate?: string;
  hint?: string;
  createdAt: number;
  updatedAt: number;
}

export interface Tombstone {
  id: string;
  deletedAt: number;
}

export interface Vault {
  version: number;
  entries: Entry[];
  categories: string[];
  tombstones: Tombstone[];
}

export const DEFAULT_CATEGORIES: string[] = ['工作', '生活', '学习', '个人'];

export function displayKind(kind: EntryKind): string {
  switch (kind) {
    case EntryKind.CREDENTIAL:
      return '凭证';
    case EntryKind.PROFILE:
      return '资料';
    case EntryKind.WORK:
      return '工作';
    case EntryKind.NOTE:
    default:
      return '笔记';
  }
}

export function createEmptyVault(): Vault {
  return {
    version: 1,
    entries: [],
    categories: DEFAULT_CATEGORIES,
    tombstones: []
  };
}

export function createEntry(label: string, value: string, kind: EntryKind = EntryKind.NOTE): Entry {
  const now = Date.now();
  return {
    id: `entry_${now}_${Math.floor(Math.random() * 100000)}`,
    kind,
    label,
    value,
    tags: [],
    createdAt: now,
    updatedAt: now
  };
}
