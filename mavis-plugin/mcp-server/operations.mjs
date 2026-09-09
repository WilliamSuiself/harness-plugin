// MemoryPets vault operations — single source of truth shared by every MCP
// tool. All operations return plain structured results (ok / locked / error /
// data); presentation lives in the tool layer.

import { randomBytes } from 'node:crypto';
import { KIND_LABELS } from './vault.mjs';

// Entry ids are short, url-safe, and unique enough for personal-vault
// cardinality (≈ 2^96 work factor against accidental collision).
function newId() {
  return randomBytes(12).toString('base64url');
}

const VALID_NEW_KINDS = new Set(['note', 'credential']);

function lockedReply() {
  return {
    ok: false,
    locked: true,
    error:
      'Vault is locked. Call memory_pets_unlock with the master password first.',
  };
}

function ensureString(value, name) {
  if (typeof value !== 'string' || !value.trim()) {
    return { ok: false, error: `${name} (non-empty string) is required` };
  }
  return null;
}

export function opStatus(vault) {
  return {
    ok: true,
    isUnlocked: vault.isUnlocked(),
    hasEnvelope: false, // resolved by the caller; this op is a sync snapshot only
    path: vault.path,
  };
}

export async function opStatusWithFs(vault) {
  const hasEnvelope = await vault.hasEnvelope();
  return { ...opStatus(vault), hasEnvelope };
}

export function opList(vault, { kind } = {}) {
  if (!vault.isUnlocked()) return lockedReply();
  let list = vault.list();
  if (kind) list = list.filter((e) => e.kind === kind);
  // Credentials' values NEVER leave the vault via list — callers must go
  // through reveal_credential explicitly. This is the same projection rule
  // the original DSH host uses.
  const safe = list.map((e) =>
    e.kind === 'credential'
      ? { ...e, value: '<HIDDEN>', hint: e.hint ?? '••••••••' }
      : e,
  );
  return { ok: true, locked: false, count: safe.length, entries: safe };
}

export async function opUpsert(vault, { id, kind, label, value, hint, tags, dueDate } = {}) {
  // 'profile' / 'work' are accepted for legacy entries but new saves should
  // use 'note' or 'credential'.
  if (!kind || !VALID_NEW_KINDS.has(kind)) {
    return { ok: false, error: 'kind must be "note" or "credential"' };
  }
  const labelErr = ensureString(label, 'label');
  if (labelErr) return labelErr;
  if (typeof value !== 'string' || value.length === 0) {
    return { ok: false, error: 'value (non-empty string) is required' };
  }
  if (tags !== undefined && (!Array.isArray(tags) || !tags.every((t) => typeof t === 'string'))) {
    return { ok: false, error: 'tags must be an array of strings' };
  }
  if (dueDate !== undefined && dueDate !== null && typeof dueDate !== 'string') {
    return { ok: false, error: 'dueDate must be a string (ISO date) if provided' };
  }
  if (!vault.isUnlocked()) return lockedReply();

  const list = vault.list();
  let targetId = id;
  const matched = list.find(
    (e) => e.kind === kind && String(e.label ?? '').trim() === String(label).trim(),
  );
  if (!targetId && matched) targetId = matched.id;
  // CRITICAL: assign a fresh id when creating a new entry. Without this, two
  // consecutive inserts (both without an explicit id) would share id=undefined
  // and the second findIndex() call would match the first entry, overwriting
  // it in place instead of appending.
  if (!targetId) targetId = newId();
  const cleanTags = Array.isArray(tags) ? tags.map((t) => t.trim()).filter(Boolean) : undefined;
  const entry = {
    id: targetId,
    kind,
    label: label.trim(),
    value,
    ...(kind === 'credential' && hint ? { hint } : {}),
    ...(cleanTags && cleanTags.length ? { tags: cleanTags } : {}),
    ...(dueDate ? { dueDate } : {}),
  };
  try {
    vault.upsert(entry);
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : String(e) };
  }
  return {
    ok: true,
    updated: !!(matched || id),
    kind,
    label: entry.label,
    value: entry.value,
    id: entry.id,
    entryCount: vault.list().length,
  };
}

export function opRemove(vault, { id, label, confirmKind } = {}) {
  if (!vault.isUnlocked()) return lockedReply();
  const list = vault.list();
  let target = null;
  if (id) {
    target = list.find((e) => e.id === id) ?? null;
  } else if (label) {
    const key = String(label).trim();
    target = list.find((e) => String(e.label ?? '').trim() === key) ?? null;
    if (!target) {
      const lower = key.toLowerCase();
      target = list.find((e) => String(e.label ?? '').toLowerCase().includes(lower)) ?? null;
    }
  }
  if (!target) {
    return {
      ok: false,
      notFound: true,
      count: list.length,
      error: id
        ? `No entry found with id=${id}. Call list first and pass the exact id.`
        : 'No matching entry found for the given label.',
    };
  }
  if (confirmKind && target.kind !== confirmKind) {
    return {
      ok: false,
      kindMismatch: true,
      error: `Kind mismatch: expected ${confirmKind} but actual entry kind is ${target.kind}.`,
    };
  }
  try {
    vault.remove(target.id);
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : String(e) };
  }
  return {
    ok: true,
    deleted: { id: target.id, kind: target.kind, label: target.label },
    remaining: vault.list().length,
  };
}

/**
 * Reveal a credential. Resolves by id → exact label → fuzzy (≥4 chars).
 * SECURITY: This is the ONLY path that returns a real credential value. The
 * list operation never includes credential values, so this is intentional.
 */
export function opReveal(vault, { id, label } = {}) {
  if (!vault.isUnlocked()) return lockedReply();
  const list = vault.list();
  const candidates = list.filter((e) => e.kind === 'credential');
  let target = null;
  let matchType = null;
  if (id) {
    target = candidates.find((e) => e.id === id) ?? null;
    if (target) matchType = 'id';
  } else {
    const labelErr = ensureString(label, 'label');
    if (labelErr) return labelErr;
    const key = String(label).trim();
    target = candidates.find((e) => String(e.label ?? '').trim() === key) ?? null;
    if (target) matchType = 'exact';
    if (!target && key.length >= 4) {
      const lower = key.toLowerCase();
      const fuzzy = candidates.filter((e) =>
        String(e.label ?? '').toLowerCase().includes(lower),
      );
      if (fuzzy.length === 1) {
        target = fuzzy[0];
        matchType = 'fuzzy';
      } else if (fuzzy.length > 1) {
        return {
          ok: false,
          ambiguous: true,
          candidates: fuzzy.map((e) => ({ id: e.id, label: e.label })),
          error: 'Multiple credentials match the label; please specify exactly.',
        };
      }
    }
  }
  if (!target) {
    return { ok: true, found: false };
  }
  return {
    ok: true,
    found: true,
    id: target.id,
    label: target.label,
    value: target.value,
    ...(target.hint ? { hint: target.hint } : {}),
    match: matchType,
  };
}

/**
 * Build a Markdown export of the current vault snapshot.
 * SECURITY: credential values are NEVER included — only label + hint +
 * a note that reveal_credential is the only way to read the value.
 */
export function opExportMarkdown(vault) {
  if (!vault.isUnlocked()) return lockedReply();
  const list = vault.list();
  const byKind = { note: [], profile: [], work: [], credential: [] };
  for (const e of list) {
    if (byKind[e.kind]) byKind[e.kind].push(e);
    else (byKind[e.kind] = byKind[e.kind] || []).push(e);
  }
  const lines = [
    '# MemoryPets 记忆库导出',
    '',
    `导出时间：${new Date().toISOString()}`,
    `条目总数：${list.length}`,
    '',
  ];
  for (const kind of Object.keys(byKind)) {
    const entries = byKind[kind];
    if (!entries.length) continue;
    lines.push(`## ${KIND_LABELS[kind] || kind}`, '');
    for (const e of entries) {
      const meta = [];
      if (Array.isArray(e.tags) && e.tags.length) meta.push('标签: ' + e.tags.join(', '));
      if (e.dueDate) meta.push('截止: ' + e.dueDate);
      const metaStr = meta.length ? ` _(${meta.join(' | ')})_` : '';
      if (kind === 'credential') {
        lines.push(
          `- **${e.label}**：🔒 已加密，内容未导出（如需查看请使用 reveal_credential）${metaStr}`,
        );
      } else {
        lines.push(`- **${e.label}**：${e.value}${metaStr}`);
      }
    }
    lines.push('');
  }
  return { ok: true, markdown: lines.join('\n'), count: list.length };
}

export function opListCategories(vault) {
  if (!vault.isUnlocked()) return lockedReply();
  return { ok: true, categories: vault.listCategories() };
}
