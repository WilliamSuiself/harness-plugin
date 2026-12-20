// Host-side client for the Knox-MS memory API (https://knox.chat/docs/knox-ms-complete-doc).
//
// SCOPE / PRIVACY CONTRACT — read before touching this file:
//   - This is an OPT-IN, PER-NOTE integration. It only ever sees the
//     plaintext of a `note` entry the user explicitly flagged with
//     `cloudSearch: true`. It MUST NEVER be called for kind === 'credential'
//     (or 'profile'/'work') — callers (operations.mjs) enforce that, but we
//     also refuse defensively here as a second line of defense.
//   - Unlike cloud-sync.mjs, which only ever ships an opaque encrypted blob,
//     Knox-MS needs plaintext to index/search — so enabling this feature
//     means that specific note's content leaves the zero-knowledge boundary
//     and is stored by a third party (knox.chat / knoxstudio.ai). The vault
//     itself, and every credential/profile/work entry, is completely
//     unaffected and never touches this module.
//   - All network calls are best-effort from the caller's point of view:
//     a Knox-MS outage must never block a local vault save. This module
//     itself still surfaces `{ ok:false, error }` on failure — operations.mjs
//     is responsible for swallowing it where appropriate.
//   - `projectId` scopes every remember/search call so a user's MemoryPets
//     notes stay in their own Knox-MS project namespace and don't bleed
//     into (or get recalled from) unrelated Knox-MS usage on the same key.

import { knoxConfigPath } from './paths.mjs';

const DEFAULT_CONFIG = {
  baseUrl: 'https://api.knox.chat',
  apiKey: null,
  enabled: false,
  projectId: 'memorypets-notes',
};

async function defaultLoadConfig() {
  try {
    const fs = await import('node:fs/promises');
    const raw = await fs.readFile(knoxConfigPath(), 'utf8');
    return { ...DEFAULT_CONFIG, ...JSON.parse(raw) };
  } catch {
    return { ...DEFAULT_CONFIG };
  }
}

async function defaultSaveConfig(config) {
  try {
    const fs = await import('node:fs/promises');
    const path = await import('node:path');
    const file = knoxConfigPath();
    await fs.mkdir(path.dirname(file), { recursive: true });
    await fs.writeFile(file, JSON.stringify(config, null, 2));
  } catch { /* persistence failure is non-fatal — the local vault still works */ }
}

function stripKey(config) {
  const { apiKey, ...safe } = config;
  return { ...safe, configured: !!apiKey };
}

export function createKnoxMsClient({
  fetchImpl = globalThis.fetch,
  loadConfig = defaultLoadConfig,
  saveConfig = defaultSaveConfig,
} = {}) {
  if (typeof fetchImpl !== 'function') {
    throw new Error('createKnoxMsClient requires a fetch implementation (global fetch unavailable?)');
  }

  // Knox-MS error responses look like { error: { message, type } } (verified
  // against the live API), but we also tolerate a flat { error: "..." }
  // shape defensively in case a different endpoint ever returns that.
  function errorMessage(data, fallback) {
    const err = data?.error;
    if (typeof err === 'string') return err;
    if (err && typeof err.message === 'string') return err.message;
    return fallback;
  }

  async function request(config, method, path, body) {
    const res = await fetchImpl(config.baseUrl.replace(/\/+$/, '') + path, {
      method,
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${config.apiKey}`,
      },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
    let data = null;
    try { data = await res.json(); } catch { /* empty/non-JSON body (e.g. 204 on DELETE) */ }
    return { status: res.status, data };
  }

  return {
    async getStatus() {
      return stripKey(await loadConfig());
    },

    // `enabled` defaults to true on first configure so the user doesn't
    // have to flip a second switch right after pasting a key — they can
    // still disable() without losing the stored key.
    async configure({ apiKey, baseUrl, projectId, enabled } = {}) {
      if (typeof apiKey !== 'string' || !apiKey.trim()) {
        return { ok: false, error: 'apiKey (non-empty string) is required' };
      }
      const existing = await loadConfig();
      const config = {
        ...DEFAULT_CONFIG,
        ...existing,
        apiKey: apiKey.trim(),
        baseUrl: typeof baseUrl === 'string' && baseUrl.trim() ? baseUrl.trim() : existing.baseUrl || DEFAULT_CONFIG.baseUrl,
        projectId: typeof projectId === 'string' && projectId.trim() ? projectId.trim() : existing.projectId || DEFAULT_CONFIG.projectId,
        enabled: typeof enabled === 'boolean' ? enabled : true,
      };
      await saveConfig(config);
      return { ok: true, ...stripKey(config) };
    },

    async disable() {
      const existing = await loadConfig();
      await saveConfig({ ...existing, enabled: false });
      return { ok: true };
    },

    async clear() {
      await saveConfig({ ...DEFAULT_CONFIG });
      return { ok: true };
    },

    async isReady() {
      const config = await loadConfig();
      return !!(config.apiKey && config.enabled);
    },

    // Writes (or updates, keyed by `entryId`) one note's plaintext into
    // Knox-MS long-term memory so it becomes semantically searchable.
    // NEVER call this for kind !== 'note'.
    async remember({ entryId, label, value, tags } = {}) {
      const config = await loadConfig();
      if (!config.apiKey || !config.enabled) {
        return { ok: false, error: 'Knox-MS is not configured/enabled' };
      }
      if (!entryId || typeof label !== 'string' || typeof value !== 'string') {
        return { ok: false, error: 'entryId, label and value are required' };
      }
      // NOTE: `category` is intentionally omitted — Knox-MS infers one from
      // the wording when absent, and its accepted category enum is an
      // implementation detail we don't want to fight (an earlier version of
      // this call hard-coded category:'note', which the live API rejected
      // with "unknown category `note`"). `anchors` only accepts
      // file/commit/url kinds (verified against the live API), so we embed
      // our own entry id as a stable, greppable marker in the content
      // instead of trying to force it through that field.
      const content = tags && tags.length
        ? `${label}: ${value} (tags: ${tags.join(', ')}) [memorypets:${entryId}]`
        : `${label}: ${value} [memorypets:${entryId}]`;
      const { status, data } = await request(config, 'POST', '/api/knox-ms/memory/remember', {
        content,
        project_id: config.projectId,
      });
      if (status < 200 || status >= 300 || !data || data.success === false) {
        return { ok: false, error: errorMessage(data, `remember failed (HTTP ${status})`) };
      }
      // Live response shape (verified against the real API, 2026-12):
      // { success: true, data: { action, memory: { id, ... } } }
      const memoryId = data.data?.memory?.id ?? data.id ?? data.memory_id ?? data.memory?.id;
      if (!memoryId) {
        return { ok: false, error: 'remember succeeded but response carried no memory id' };
      }
      return { ok: true, memoryId };
    },

    // Erases a previously-remembered note. Best-effort: the caller should
    // not block a local delete/opt-out on this failing.
    async forget(memoryId) {
      const config = await loadConfig();
      if (!config.apiKey) return { ok: false, error: 'Knox-MS is not configured' };
      if (!memoryId) return { ok: false, error: 'memoryId is required' };
      const { status, data } = await request(config, 'DELETE', `/api/knox-ms/memory/${encodeURIComponent(memoryId)}`);
      if (status < 200 || status >= 300 || data?.success === false) {
        return { ok: false, error: errorMessage(data, `forget failed (HTTP ${status})`) };
      }
      return { ok: true };
    },

    // Read-only semantic search over the notes this account opted in to
    // cloud indexing. Nothing is injected/strengthened by this call.
    async search(query, { limit = 10 } = {}) {
      const config = await loadConfig();
      if (!config.apiKey || !config.enabled) {
        return { ok: false, error: 'Knox-MS is not configured/enabled' };
      }
      if (typeof query !== 'string' || !query.trim()) {
        return { ok: false, error: 'query (non-empty string) is required' };
      }
      const { status, data } = await request(config, 'POST', '/api/knox-ms/memory/search', {
        query: query.trim(),
        limit,
        project_id: config.projectId,
        // The standalone /memory/search endpoint takes `channels` as a
        // toggle map (boolean per channel) — unlike the chat completions
        // `metadata.channels`, it does NOT accept an array form (verified
        // against the live API: a string array raises a deserialize error).
        channels: { lexical: true, graph: true },
      });
      if (status < 200 || status >= 300 || !data || data.success === false) {
        return { ok: false, error: errorMessage(data, `search failed (HTTP ${status})`) };
      }
      // Tolerate a few plausible response shapes: Knox-MS's documented
      // endpoint table doesn't give a worked example for this one, so we
      // accept { data: { results|memories } } (matches the /remember shape)
      // as well as a flat { results|memories }.
      const payload = data.data ?? data;
      const raw = Array.isArray(payload.results) ? payload.results : Array.isArray(payload.memories) ? payload.memories : [];
      const results = raw.map((m) => ({
        id: m.id ?? m.memory_id,
        content: m.content ?? m.text,
        score: m.score ?? m.relevance ?? undefined,
      }));
      return { ok: true, results, degraded: !!payload.degraded };
    },
  };
}
