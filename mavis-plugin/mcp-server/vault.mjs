// MemoryPets vault — end-to-end encrypted notebook.
//
// Storage layout (default, override with MEMORY_PETS_HOME):
//   $MEMORY_PETS_HOME/vault.json   — single envelope on disk, format:
//   {
//     "version": 1,
//     "kdf": { "salt": "<b64>", "iterations": 250000, "keyLen": 256 },
//     "iv":   "<b64>",
//     "ciphertext": "<b64>"        — AES-GCM(JSON(snapshot))
//   }
//
// Snapshot (decrypted payload) shape:
//   { "version": 1, "entries": [...], "categories": [...], "tombstones": [...] }
//
// The on-disk file NEVER contains the master password or the derived key —
// the in-process CryptoKey is held only in memory until lock() is called.

import {
  decryptString,
  deriveKey,
  encryptString,
  fromBase64,
  randomBytes,
  toBase64,
} from './crypto.mjs';
import { promises as fs } from 'node:fs';
import path from 'node:path';
import os from 'node:os';

const PBKDF2_ITERATIONS = 250_000;
const SALT_LEN = 16;
const IV_LEN = 12;
export const DEFAULT_CATEGORIES = ['工作', '生活', '学习', '个人'];

export const VAULT_VERSION = 1;
export const KIND_LABELS = {
  note: '笔记',
  profile: '个人资料（旧）',
  work: '工作（旧）',
  credential: '凭证',
};
// 'note' is the only kind for new entries. 'profile' / 'work' are kept ONLY
// for backward compatibility with vaults sealed by older hosts.
const VALID_NEW_KINDS = new Set(['note', 'credential']);
const ALL_KINDS = new Set(['note', 'profile', 'work', 'credential']);

const isEntry = (v) =>
  v &&
  typeof v === 'object' &&
  typeof v.id === 'string' &&
  ALL_KINDS.has(v.kind) &&
  typeof v.label === 'string' &&
  typeof v.value === 'string' &&
  typeof v.createdAt === 'number' &&
  typeof v.updatedAt === 'number' &&
  (v.tags === undefined || (Array.isArray(v.tags) && v.tags.every((t) => typeof t === 'string'))) &&
  (v.dueDate === undefined || typeof v.dueDate === 'string');

const isStringArray = (v) => Array.isArray(v) && v.every((t) => typeof t === 'string');

const isTombstone = (v) =>
  v && typeof v === 'object' && typeof v.id === 'string' && typeof v.deletedAt === 'number';

const isSnapshot = (v) =>
  v &&
  typeof v === 'object' &&
  v.version === VAULT_VERSION &&
  Array.isArray(v.entries) &&
  v.entries.every(isEntry) &&
  (v.categories === undefined || isStringArray(v.categories)) &&
  (v.tombstones === undefined || (Array.isArray(v.tombstones) && v.tombstones.every(isTombstone)));

const dedupeCaseInsensitive = (list) => {
  const seen = new Set();
  const out = [];
  for (const raw of list) {
    const name = String(raw ?? '').trim();
    if (!name) continue;
    const key = name.toLowerCase();
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(name);
  }
  return out;
};

const emptySnapshot = () => ({
  version: VAULT_VERSION,
  entries: [],
  categories: [...DEFAULT_CATEGORIES],
  tombstones: [],
});

export function defaultVaultPath() {
  const home = process.env.MEMORY_PETS_HOME?.trim() || path.join(os.homedir(), '.memory-pets');
  return path.join(home, 'vault.json');
}

export class Vault {
  /**
   * @param {string} [storagePath] - path to vault.json; defaults to defaultVaultPath()
   */
  constructor(storagePath) {
    this.path = storagePath || defaultVaultPath();
    this.snapshot = emptySnapshot();
    this.key = null;
  }

  isUnlocked() {
    return this.key !== null;
  }

  assertUnlocked() {
    if (!this.key) throw new Error('Vault is locked. Call unlock() first.');
  }

  list() {
    this.assertUnlocked();
    return this.snapshot.entries;
  }

  get(id) {
    this.assertUnlocked();
    return this.snapshot.entries.find((e) => e.id === id);
  }

  listCategories() {
    this.assertUnlocked();
    return [...(this.snapshot.categories || [])];
  }

  upsert(entry) {
    this.assertUnlocked();
    const now = Date.now();
    const idx = this.snapshot.entries.findIndex((e) => e.id === entry.id);
    const next = { ...entry, updatedAt: now };
    const entries = [...this.snapshot.entries];
    if (idx >= 0) {
      entries[idx] = { ...entries[idx], ...next, createdAt: entries[idx].createdAt };
    } else {
      entries.push({ value: '', ...next, createdAt: now });
    }
    const categories = Array.isArray(entry.tags) && entry.tags.length
      ? dedupeCaseInsensitive([...(this.snapshot.categories || []), ...entry.tags])
      : (this.snapshot.categories || []);
    const tombstones = (this.snapshot.tombstones || []).filter((t) => t.id !== next.id);
    this.snapshot = { version: VAULT_VERSION, entries, categories, tombstones };
  }

  remove(id) {
    this.assertUnlocked();
    const tombstones = [
      ...(this.snapshot.tombstones || []).filter((t) => t.id !== id),
      { id, deletedAt: Date.now() },
    ];
    this.snapshot = {
      version: VAULT_VERSION,
      entries: this.snapshot.entries.filter((e) => e.id !== id),
      categories: this.snapshot.categories || [],
      tombstones,
    };
  }

  mergeSnapshot(remoteSnapshot) {
    this.assertUnlocked();
    const remote = remoteSnapshot && typeof remoteSnapshot === 'object' ? remoteSnapshot : {};
    const tombById = new Map();
    for (const t of [...(this.snapshot.tombstones || []), ...(remote.tombstones || [])]) {
      const prev = tombById.get(t.id);
      if (!prev || t.deletedAt > prev.deletedAt) tombById.set(t.id, t);
    }
    const byId = new Map();
    for (const e of this.snapshot.entries) byId.set(e.id, e);
    for (const e of remote.entries || []) {
      const local = byId.get(e.id);
      if (!local || (e.updatedAt || 0) > (local.updatedAt || 0)) byId.set(e.id, e);
    }
    const entries = [...byId.values()].filter((e) => {
      const tomb = tombById.get(e.id);
      return !tomb || tomb.deletedAt < (e.updatedAt || 0);
    });
    const categories = dedupeCaseInsensitive([
      ...(this.snapshot.categories || []),
      ...(remote.categories || []),
    ]);
    this.snapshot = {
      version: VAULT_VERSION,
      entries,
      categories,
      tombstones: [...tombById.values()],
    };
  }

  lock() {
    this.key = null;
    this.snapshot = emptySnapshot();
  }

  /** Returns true if a sealed envelope exists on disk. */
  async hasEnvelope() {
    try {
      await fs.access(this.path);
      return true;
    } catch {
      return false;
    }
  }

  /**
   * Decrypt the on-disk envelope. Throws on wrong password or corruption.
   * If no envelope exists yet, just derives a fresh key (caller must then
   * sealWith() to persist).
   */
  async unlock(password) {
    if (typeof password !== 'string' || !password) {
      throw new Error('Master password is required.');
    }
    let raw;
    try {
      raw = await fs.readFile(this.path, 'utf8');
    } catch (e) {
      if (e.code === 'ENOENT') {
        // First-run: derive a fresh key with a brand-new salt. The user must
        // call setup() to seal the empty snapshot.
        const salt = randomBytes(SALT_LEN);
        this.key = await deriveKey(password, salt, PBKDF2_ITERATIONS);
        this.snapshot = emptySnapshot();
        return;
      }
      throw e;
    }
    let envelope;
    try {
      envelope = JSON.parse(raw);
    } catch {
      throw new Error('Vault file is not valid JSON.');
    }
    if (!envelope || envelope.version !== VAULT_VERSION) {
      throw new Error('Vault file has unsupported version.');
    }
    const salt = fromBase64(envelope.kdf.salt);
    const iv = fromBase64(envelope.iv);
    const key = await deriveKey(password, salt, envelope.kdf.iterations);
    let json;
    try {
      json = await decryptString(key, iv, envelope.ciphertext);
    } catch {
      throw new Error('Wrong master password.');
    }
    const parsed = JSON.parse(json);
    if (!isSnapshot(parsed)) throw new Error('Vault payload corrupted.');
    this.key = key;
    this.snapshot = {
      version: VAULT_VERSION,
      entries: parsed.entries,
      categories: Array.isArray(parsed.categories) ? parsed.categories : [...DEFAULT_CATEGORIES],
      tombstones: Array.isArray(parsed.tombstones) ? parsed.tombstones : [],
    };
  }

  /** Persist current snapshot as a new envelope (overwrites any existing one). */
  async sealWith(password) {
    this.assertUnlocked();
    if (typeof password !== 'string' || !password) {
      throw new Error('Master password is required.');
    }
    const salt = randomBytes(SALT_LEN);
    const iv = randomBytes(IV_LEN);
    const key = await deriveKey(password, salt, PBKDF2_ITERATIONS);
    const ct = await encryptString(key, iv, JSON.stringify(this.snapshot));
    const envelope = {
      version: VAULT_VERSION,
      kdf: { salt: toBase64(salt), iterations: PBKDF2_ITERATIONS, keyLen: 256 },
      ciphertext: ct,
      iv: toBase64(iv),
    };
    await fs.mkdir(path.dirname(this.path), { recursive: true });
    // Atomic write: stage to .tmp then rename. Avoids half-written vault
    // files if the process dies mid-seal.
    const tmp = `${this.path}.tmp`;
    await fs.writeFile(tmp, JSON.stringify(envelope, null, 2), { mode: 0o600 });
    await fs.rename(tmp, this.path);
  }

  /**
   * Re-encrypt the current snapshot with a new password WITHOUT requiring a
   * prior unlock(). Used by change_password.
   */
  async resealWith(oldPassword, newPassword) {
    await this.unlock(oldPassword);
    try {
      await this.sealWith(newPassword);
    } finally {
      this.lock();
    }
  }
}
