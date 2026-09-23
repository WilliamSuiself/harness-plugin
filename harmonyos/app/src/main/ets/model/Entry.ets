/**
 * 笔记条目。
 *
 * 字段名 / 默认值与 packages/host/lib/intent.mjs / operations.mjs / Flutter
 * 端的 lib/models/entry.dart 保持一致 —— 三端读写的 vault JSON 必须能互通。
 *
 * 注意：ArkTS 不支持枚举的 raw 值和 fromRaw 工厂，这里的 fromKind 把
 * "note" / "credential" / "profile" / "work" 折成同一类 EntryKind，
 * 并以字符串形式落地到 JSON（kind.raw）。
 */

export type EntryKind = 'note' | 'credential' | 'profile' | 'work'

const ENTRY_KINDS: EntryKind[] = ['note', 'credential', 'profile', 'work']

export function fromKind(raw: string | undefined | null): EntryKind {
  if (raw && ENTRY_KINDS.indexOf(raw as EntryKind) >= 0) {
    return raw as EntryKind
  }
  return 'note'
}

export function kindDisplay(kind: EntryKind): string {
  switch (kind) {
    case 'note':
      return '笔记'
    case 'credential':
      return '凭证'
    case 'profile':
      return '资料'
    case 'work':
      return '工作'
  }
}

export interface Entry {
  id: string
  kind: EntryKind
  label: string
  value: string
  tags: string[]
  dueDate?: string
  hint?: string
  createdAt: number
  updatedAt: number
}

export function entryFromJson(json: Record<string, Object>): Entry {
  const tagsRaw = json['tags'] as Array<string> | undefined
  const tags = tagsRaw ? tagsRaw : []
  const createdAt = Number(json['createdAt'] ?? 0)
  const updatedAt = Number(json['updatedAt'] ?? 0)
  return {
    id: String(json['id'] ?? ''),
    kind: fromKind(json['kind'] as string | undefined),
    label: String(json['label'] ?? ''),
    value: String(json['value'] ?? ''),
    tags: tags,
    dueDate: (json['dueDate'] as string) ?? undefined,
    hint: (json['hint'] as string) ?? undefined,
    createdAt: createdAt,
    updatedAt: updatedAt
  }
}

export function entryToJson(e: Entry): Record<string, Object> {
  const out: Record<string, Object> = {
    'id': e.id,
    'kind': e.kind,
    'label': e.label,
    'value': e.value,
    'tags': e.tags,
    'createdAt': e.createdAt,
    'updatedAt': e.updatedAt
  }
  if (e.dueDate !== undefined) {
    out['dueDate'] = e.dueDate
  }
  if (e.hint !== undefined) {
    out['hint'] = e.hint
  }
  return out
}

export function entryFromInput(input: {
  id: string,
  kind: EntryKind,
  label: string,
  value: string,
  tags?: string[],
  dueDate?: string,
  hint?: string,
  createdAt?: number
}): Entry {
  const now = Date.now()
  return {
    id: input.id,
    kind: input.kind,
    label: input.label,
    value: input.value,
    tags: input.tags ?? [],
    dueDate: input.dueDate,
    hint: input.hint,
    createdAt: input.createdAt ?? now,
    updatedAt: now
  }
}
