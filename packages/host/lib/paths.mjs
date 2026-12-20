// Filesystem path resolution for the MemoryPets host plugin.
//
// All defaults that previously lived inside `index.mjs` (and the README's
// inline `loadEnvelope` / `saveEnvelope` snippet) now funnel through this
// module so the convention has a single source of truth.
//
// Resolution order for the DSH home directory:
//   1. process.env.DSH_HOME                              (preferred; matches dsh CLI)
//   2. ~/.dsh  (matches dsh CLI's own default for the user, NOT cwd —
//      avoids leaking an absolute cwd/.dsh-home path into error messages
//      when the host is launched from a third-party working directory)
//   3. <cwd>/.dsh-home (last-resort legacy fallback)
//
// Important: nothing in this module ever reads or writes a file. Path
// computation is pure. File I/O lives in `index.mjs` and is wrapped in
// try/catch so a missing file is a no-op, never an ENOENT crash.

import { resolve, join, isAbsolute } from 'node:path';
import { homedir } from 'node:os';

function legacyDshHome() {
  // Best-effort: only call process.cwd() if it resolves to an absolute path;
  // some sandbox environments expose a virtual cwd where resolve() would
  // throw. Fall back to ~/.dsh in that case.
  try {
    const cwd = process.cwd();
    return isAbsolute(cwd) ? resolve(cwd, '.dsh-home') : join(homedir(), '.dsh');
  } catch {
    return join(homedir(), '.dsh');
  }
}

export function resolveDshHome() {
  if (process.env.DSH_HOME) {
    return resolve(process.env.DSH_HOME);
  }
  // Prefer the user-level ~/.dsh (matches dsh CLI default) so the absolute
  // path never leaks the cwd of whatever process launched us.
  return join(homedir(), '.dsh');
}

export const ENVELOPE_FILENAME = 'memorypets.envelope.json';
export const CODEWORDS_FILENAME = 'memorypets.codewords.json';
export const SETTINGS_FILENAME = 'memorypets.settings.json';
export const NOTES_FILENAME = 'memorypets.notes.json';
export const CLOUD_CONFIG_FILENAME = 'memorypets.cloud.json';
export const KNOX_CONFIG_FILENAME = 'memorypets.knox.json';

export function envelopePath() {
  return join(resolveDshHome(), ENVELOPE_FILENAME);
}

export function codewordsPath() {
  return join(resolveDshHome(), CODEWORDS_FILENAME);
}

// Non-secret settings (feature toggles). Never contains passwords/secrets —
// safe to read even while the vault is locked.
export function settingsPath() {
  return join(resolveDshHome(), SETTINGS_FILENAME);
}

// Plaintext entries file, used ONLY when the user has explicitly disabled
// encryption via settings. Never written to while encryption is enabled.
export function notesPath() {
  return join(resolveDshHome(), NOTES_FILENAME);
}

// Cloud-sync account config: { serverUrl, username, token, lastKnownVersion,
// deviceId }. Contains a SESSION TOKEN (bearer credential for the sync
// relay account), never the vault master password and never the vault
// plaintext — safe to read even while the vault is locked.
export function cloudConfigPath() {
  return join(resolveDshHome(), CLOUD_CONFIG_FILENAME);
}

// Knox-MS (https://knox.chat) optional semantic-search integration config:
// { baseUrl, apiKey, enabled, projectId }. Contains a THIRD-PARTY API KEY —
// never the vault master password, never the vault plaintext — but unlike
// cloudConfigPath() this key, if leaked, grants a third party read/write
// access to whatever notes the user opted in to cloud indexing. Treat it
// with the same care as any other API credential file.
export function knoxConfigPath() {
  return join(resolveDshHome(), KNOX_CONFIG_FILENAME);
}

export { legacyDshHome };