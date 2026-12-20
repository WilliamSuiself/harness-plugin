// Shared MemoryPets vault operations.
//
// Both the LLM-facing tools (./tools.mjs) and the code-word direct-apply
// bypass route (./index.mjs) need to run the exact same five actions
// (status / list / upsert / remove / reveal) against ctx.memoryPets.
// Previously each caller re-implemented its own copy of this logic, which
// meant validation rules and matching semantics could silently drift apart.
// This module is the single source of truth: it only returns plain
// structured results (ok / locked / error / data) and never formats
// human-facing text — presentation (English tool messages vs. Chinese
// direct-apply replies) stays in the respective callers.

/**
 * Safe async list helper. Uses the async service.listEntries() bridge when
 * available (the Host → Client safe projection) and falls back to a sync
 * vault.list() guarded by try/catch. ALWAYS await it — never synchronous.
 */
export async function safeList(service) {
  try {
    if (typeof service.listEntries === 'function') {
      const out = await service.listEntries();
      if (Array.isArray(out)) return out;
    }
    const direct = service.list?.();
    return Array.isArray(direct) ? direct : [];
  } catch {
    return [];
  }
}

export async function opStatus(service) {
  const isUnlocked = !!service.isUnlocked?.();
  let hasEnvelope = false;
  try { hasEnvelope = !!(service.hasEnvelope ? await service.hasEnvelope() : false); } catch {}
  return { ok: true, isUnlocked, hasEnvelope };
}

export async function opList(service, { kind } = {}) {
  if (!service.isUnlocked?.()) return { ok: false, locked: true };
  let list = await safeList(service);
  if (kind) list = list.filter((e) => e.kind === kind);
  const safe = list.map((e) =>
    e.kind === 'credential' ? { ...e, value: '<HIDDEN>', hint: e.hint ?? '\u2022'.repeat(8) } : e,
  );
  return { ok: true, locked: false, count: safe.length, entries: safe };
}

// 'note' is the current general-purpose kind (work items / plans / family
// matters / anything non-secret). 'profile' and 'work' are accepted here
// ONLY so pre-existing entries can still be edited in place — new saves
// should use 'note' or 'credential'.
const VALID_KINDS = ['note', 'profile', 'work', 'credential'];

export async function opUpsert(service, { id, kind, label, value, hint, tags, dueDate, cloudSearch } = {}) {
  if (!VALID_KINDS.includes(kind)) {
    return { ok: false, error: 'kind must be note | credential (profile | work accepted for legacy entries)' };
  }
  if (typeof label !== 'string' || !label.trim()) {
    return { ok: false, error: 'label (non-empty string) is required' };
  }
  if (typeof value !== 'string' || value.length === 0) {
    return { ok: false, error: 'value (non-empty string) is required' };
  }
  if (tags !== undefined && (!Array.isArray(tags) || !tags.every((t) => typeof t === 'string'))) {
    return { ok: false, error: 'tags must be an array of strings' };
  }
  if (dueDate !== undefined && dueDate !== null && typeof dueDate !== 'string') {
    return { ok: false, error: 'dueDate must be a string (ISO date) if provided' };
  }
  // SECURITY: cloud semantic search (Knox-MS) is strictly opt-in and
  // strictly limited to kind='note' — a credential (or legacy profile/work)
  // entry must NEVER leave the encrypted vault in plaintext for indexing.
  if (cloudSearch !== undefined && typeof cloudSearch !== 'boolean') {
    return { ok: false, error: 'cloudSearch must be a boolean if provided' };
  }
  if (cloudSearch === true && kind !== 'note') {
    return { ok: false, error: 'cloudSearch is only available for kind=note' };
  }
  if (!service.isUnlocked?.()) return { ok: false, locked: true };
  const list = await safeList(service);
  let targetId = id;
  const matched = list.find(
    (e) => e.kind === kind && String(e.label ?? '').trim() === String(label).trim(),
  );
  if (!targetId && matched) targetId = matched.id;
  const cleanTags = Array.isArray(tags) ? tags.map((t) => t.trim()).filter(Boolean) : undefined;
  // Preserve a previously-assigned Knox-MS memory id unless this call is
  // explicitly turning cloudSearch off (handled further down).
  const keepKnoxId = kind === 'note' && cloudSearch !== false ? matched?.knoxMemoryId : undefined;
  const entry = {
    id: targetId,
    kind,
    label: label.trim(),
    value,
    ...(kind === 'credential' && hint ? { hint } : {}),
    ...(cleanTags && cleanTags.length ? { tags: cleanTags } : {}),
    ...(dueDate ? { dueDate } : {}),
    ...(kind === 'note' && cloudSearch !== undefined ? { cloudSearch } : {}),
    ...(keepKnoxId ? { knoxMemoryId: keepKnoxId } : {}),
  };
  let savedId;
  try {
    savedId = await service.upsert(entry);
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : String(e) };
  }
  // On a brand-new entry, `targetId`/`entry.id` were undefined — the vault
  // layer generates the real id and (per the service contract) returns it.
  // We need that id to key the Knox-MS memory to this exact entry.
  const finalId = targetId || (typeof savedId === 'string' ? savedId : undefined) || entry.id;
  // Best-effort Knox-MS sync. `service.knox` is an optional capability
  // (see packages/host/lib/knox-ms.mjs) — a missing/unconfigured/unreachable
  // Knox-MS must NEVER fail or roll back the local save above.
  if (service.knox && kind === 'note') {
    try {
      if (cloudSearch === true) {
        const r = await service.knox.remember({ entryId: finalId, label: entry.label, value: entry.value, tags: cleanTags });
        if (r?.ok && r.memoryId && finalId) {
          await service.upsert({ ...entry, id: finalId, knoxMemoryId: r.memoryId });
        }
      } else if (cloudSearch === false && matched?.knoxMemoryId) {
        await service.knox.forget(matched.knoxMemoryId);
      }
    } catch { /* Knox-MS is best-effort — local vault state already saved above */ }
  }
  const after = await safeList(service);
  return {
    ok: true,
    updated: !!(matched || id),
    kind,
    label: entry.label,
    value: entry.value,
    entryCount: after.length,
  };
}

/**
 * Removes an entry, resolved either by exact `id`, or by `label`
 * (exact match first, then case-insensitive substring match).
 */
export async function opRemove(service, { id, label, confirmKind } = {}) {
  if (!service.isUnlocked?.()) return { ok: false, locked: true };
  const list = await safeList(service);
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
    await service.remove(target.id);
  } catch (e) {
    return { ok: false, error: e instanceof Error ? e.message : String(e) };
  }
  // Best-effort: erase the Knox-MS copy too, if this note had opted in to
  // cloud semantic search. Never blocks the local delete above.
  if (service.knox && target.knoxMemoryId) {
    try { await service.knox.forget(target.knoxMemoryId); } catch {}
  }
  const after = await safeList(service);
  return {
    ok: true,
    deleted: { id: target.id, kind: target.kind, label: target.label },
    remaining: after.length,
  };
}

/**
 * Read-only semantic search over notes the user explicitly opted in to
 * Knox-MS cloud indexing (`cloudSearch: true`). Requires `service.knox`
 * (see packages/host/lib/knox-ms.mjs) to be configured and enabled —
 * returns a clear, non-crashing error otherwise so the LLM tool / UI can
 * explain what's missing instead of silently returning nothing.
 */
export async function opSearchNotesSemantic(service, { query, limit } = {}) {
  if (typeof query !== 'string' || !query.trim()) {
    return { ok: false, error: 'query (non-empty string) is required' };
  }
  if (!service.isUnlocked?.()) return { ok: false, locked: true };
  if (!service.knox) {
    return { ok: false, error: 'Knox-MS semantic search is not configured on this host.' };
  }
  const ready = await service.knox.isReady?.();
  if (!ready) {
    return { ok: false, error: 'Knox-MS is not configured/enabled. Set an API key first.' };
  }
  const result = await service.knox.search(query, { limit });
  if (!result.ok) return result;
  return { ok: true, query, count: result.results.length, results: result.results, degraded: !!result.degraded };
}

/**
 * Decrypts and returns a credential value. Delegates entirely to
 * `service.revealCredential`, which is the ONLY authoritative decrypt path
 * and reads the raw vault (matching semantics: id → exact label → fuzzy
 * (≥4 chars) → ambiguity-error).
 *
 * SECURITY:
 *   - We do NOT inspect `safeList` here. The client-safe projection always
 *     projects credential values to the literal sentinel `'<HIDDEN>'`, so
 *     any "exact match" against it would be useless anyway. Reading the raw
 *     vault directly from the service is what guarantees the decrypted
 *     secret never leaks via a safe-list side channel.
 *   - The service enforces an `ambiguous` signal when a fuzzy match produces
 *     multiple candidates. We propagate that as `{ ok: false, ambiguous: true }`
 *     so callers (HTTP / direct-apply / LLM tool) can prompt the user for a
 *     more specific label.
 *
 * Result shape:
 *   - { ok: true, found: true, value, label?, match?, matchedLabel? } on success
 *   - { ok: true, found: false }                                            on no match
 *   - { ok: false, ambiguous: true, candidates, error }                    on multi-match
 *   - { ok: false, locked: true }                                          on locked vault
 *   - { ok: false, error }                                                 on missing/empty label
 */
const KIND_LABELS = { note: '笔记', profile: '个人资料（旧）', work: '工作（旧）', credential: '凭证' };

/**
 * Builds a Markdown export of the current vault snapshot.
 *
 * SECURITY: credential values are NEVER included in the export — only the
 * label (and hint, if any) are listed, with a note that the value must be
 * retrieved via reveal. This keeps a plain-text export file from becoming
 * a secondary leak surface for secrets.
 */
export async function opExportMarkdown(service) {
  if (!service.isUnlocked?.()) return { ok: false, locked: true };
  const list = await safeList(service);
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
        lines.push(`- **${e.label}**：🔒 已加密，内容未导出（如需查看请使用揭示功能）${metaStr}`);
      } else {
        lines.push(`- **${e.label}**：${e.value}${metaStr}`);
      }
    }
    lines.push('');
  }
  return { ok: true, markdown: lines.join('\n'), count: list.length };
}

export async function opReveal(service, { label } = {}) {
  if (typeof label !== 'string' || !label.trim()) {
    return { ok: false, error: 'label (non-empty string) is required' };
  }
  if (!service.isUnlocked?.()) return { ok: false, locked: true };
  if (typeof service.revealCredential !== 'function') {
    // Defensive: should never happen for a real MemoryPets service. Returning
    // a structured "not found" here keeps downstream callers from breaking.
    return { ok: true, found: false, error: 'revealCredential unavailable on this service' };
  }
  const raw = await service.revealCredential(label);
  if (raw === undefined) {
    return { ok: true, found: false };
  }
  if (raw && raw.ambiguous) {
    return {
      ok: false,
      ambiguous: true,
      candidates: raw.candidates,
      error: 'Multiple credentials match the label; please specify exactly.',
    };
  }
  if (raw && typeof raw.value === 'string') {
    return {
      ok: true,
      found: true,
      // Prefer the matchedLabel when the service resolved via fuzzy match —
      // it tells the LLM/user which credential was actually decrypted.
      label: raw.matchedLabel ?? label,
      value: raw.value,
      ...(raw.match ? { match: raw.match } : {}),
    };
  }
  return { ok: true, found: false };
}
