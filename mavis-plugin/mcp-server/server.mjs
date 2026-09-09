#!/usr/bin/env node
// MemoryPets MCP server (stdio transport, zero dependencies).
//
// Implements the Model Context Protocol over newline-delimited JSON-RPC 2.0
// on stdin/stdout. Only `initialize`, `tools/list`, and `tools/call` are
// supported. Every tool returns `{ content: [{ type: 'text', text: JSON }] }`
// per the MCP tool-result spec.
//
// The vault lives at $MEMORY_PETS_HOME/vault.json (default
// ~/.memory-pets/vault.json). On startup, if MEMORY_PETS_PASSWORD is set in
// the environment, the server auto-unlocks the vault. Otherwise the LLM
// must call memory_pets_unlock interactively (the password then lives in
// this process memory only — never persisted).

import { Vault, defaultVaultPath } from './vault.mjs';
import {
  opStatusWithFs,
  opList,
  opUpsert,
  opRemove,
  opReveal,
  opExportMarkdown,
  opListCategories,
} from './operations.mjs';

const PROTOCOL_VERSION = '2024-11-05';
const SERVER_INFO = {
  name: 'memory-pets',
  version: '0.1.0',
};
const INSTRUCTIONS =
  'MemoryPets is an end-to-end encrypted notebook. Three entry kinds: ' +
  '"note" (general), "profile"/"work" (legacy, read-only), "credential" ' +
  '(secrets — values are HIDDEN in list output, only reveal_credential ' +
  'returns the plaintext). The vault is locked until memory_pets_unlock ' +
  'is called or MEMORY_PETS_PASSWORD is set in the server environment.';

const vault = new Vault();

// Mutations (upsert / remove) modify the in-memory snapshot only. After each
// successful mutation we seal the envelope to disk so the change outlives
// the MCP server process. Sealing does PBKDF2 (250k iterations) + AES-GCM,
// which costs ~1s on a modern laptop; we accept the overhead for personal
// use where one write = one keystroke the user actually wanted to keep.
//
// We re-derive the key from the current password rather than caching it
// (CryptoKey is non-extractable, so we go through the env or interactive
// unlock once and store the password for auto-reseal). The password is held
// only in this module's closure and wiped on lock().
let lastPassword = null;

// Resolved after the optional env-driven auto-unlock attempt finishes. Every
// tool call awaits this so the user can't race the IIFE.
let autoUnlockDone;
const autoUnlockReady = new Promise((resolve) => {
  autoUnlockDone = resolve;
});

// ---- Tool catalog ---------------------------------------------------------

const TOOLS = [
  {
    name: 'memory_pets_status',
    description:
      'Check whether the vault is unlocked and whether a sealed envelope ' +
      'exists on disk. Safe to call at any time.',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
    handler: async () => opStatusWithFs(vault),
  },
  {
    name: 'memory_pets_unlock',
    description:
      'Decrypt the on-disk envelope with the master password. If no ' +
      'envelope exists yet, this derives a fresh key and the caller MUST ' +
      'follow up with memory_pets_setup to seal the empty vault. The ' +
      'password is held in process memory only; pass it through tool ' +
      'arguments (not via tool description strings).',
    inputSchema: {
      type: 'object',
      properties: { password: { type: 'string', description: 'Master password.' } },
      required: ['password'],
      additionalProperties: false,
    },
    handler: async ({ password }) => {
      try {
        await vault.unlock(password);
        const hadEnvelope = await vault.hasEnvelope();
        lastPassword = password;
        return {
          ok: true,
          isUnlocked: true,
          hadEnvelope,
          hint: hadEnvelope
            ? 'Vault unlocked.'
            : 'No envelope found. This is a fresh vault — call memory_pets_setup with a password to seal it.',
        };
      } catch (e) {
        return { ok: false, error: e instanceof Error ? e.message : String(e) };
      }
    },
  },
  {
    name: 'memory_pets_setup',
    description:
      'First-run: seal the (currently empty) in-memory snapshot with a ' +
      'master password, writing the envelope to disk. After this, the ' +
      'password is required to read entries. Subsequent calls are no-ops ' +
      'unless force=true is passed (which OVERWRITES the existing ' +
      'envelope — never call this on a populated vault).',
    inputSchema: {
      type: 'object',
      properties: {
        password: { type: 'string', description: 'Master password to seal with.' },
        force: {
          type: 'boolean',
          default: false,
          description: 'Overwrite an existing envelope. Destructive.',
        },
      },
      required: ['password'],
      additionalProperties: false,
    },
    handler: async ({ password, force = false }) => {
      if (!vault.isUnlocked()) {
        return { ok: false, locked: true, error: 'Call memory_pets_unlock first.' };
      }
      const exists = await vault.hasEnvelope();
      if (exists && !force) {
        return {
          ok: false,
          error: 'Vault envelope already exists. Pass force=true to overwrite (DESTRUCTIVE).',
        };
      }
      try {
        await vault.sealWith(password);
        lastPassword = password;
        return { ok: true, sealed: true, path: vault.path, overwritten: exists };
      } catch (e) {
        return { ok: false, error: e instanceof Error ? e.message : String(e) };
      }
    },
  },
  {
    name: 'memory_pets_lock',
    description:
      'Drop the in-memory key and clear the decrypted snapshot. The ' +
      'envelope on disk is untouched. Call this when stepping away from a ' +
      'shared machine.',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
    handler: async () => {
      vault.lock();
      lastPassword = null;
      return { ok: true, isUnlocked: false };
    },
  },
  {
    name: 'memory_pets_list',
    description:
      'List entries, optionally filtered by kind. Credential values are ' +
      'always projected to "<HIDDEN>" — use memory_pets_reveal to read a ' +
      'real credential value.',
    inputSchema: {
      type: 'object',
      properties: {
        kind: {
          type: 'string',
          enum: ['note', 'profile', 'work', 'credential'],
          description: 'Optional kind filter.',
        },
      },
      additionalProperties: false,
    },
    handler: async ({ kind } = {}) => opList(vault, { kind }),
  },
  {
    name: 'memory_pets_upsert',
    description:
      'Create or update an entry. Matching (kind, label) is exact and ' +
      'case-sensitive. If an entry with the same (kind, label) already ' +
      'exists, this updates it in place; otherwise a new entry is created ' +
      'with a fresh id. Tags may auto-register as categories.',
    inputSchema: {
      type: 'object',
      properties: {
        kind: { type: 'string', enum: ['note', 'credential'] },
        label: { type: 'string' },
        value: { type: 'string' },
        hint: {
          type: 'string',
          description: 'Optional human-readable hint for credentials only.',
        },
        tags: { type: 'array', items: { type: 'string' } },
        dueDate: { type: 'string', description: 'ISO date string.' },
        id: { type: 'string', description: 'Optional explicit id for in-place updates.' },
      },
      required: ['kind', 'label', 'value'],
      additionalProperties: false,
    },
    handler: async (args) => {
      const result = await opUpsert(vault, args);
      if (result.ok && lastPassword) {
        try {
          await vault.sealWith(lastPassword);
        } catch (e) {
          return {
            ok: false,
            error: `Saved in memory but failed to seal envelope: ${e instanceof Error ? e.message : String(e)}`,
          };
        }
      }
      return result;
    },
  },
  {
    name: 'memory_pets_remove',
    description:
      'Delete an entry. Resolves by exact id, or by label (exact → ' +
      'case-insensitive substring). Set confirmKind to "credential" when ' +
      'removing a credential to prevent accidental kind confusion.',
    inputSchema: {
      type: 'object',
      properties: {
        id: { type: 'string' },
        label: { type: 'string' },
        confirmKind: { type: 'string', enum: ['note', 'credential', 'profile', 'work'] },
      },
      additionalProperties: false,
    },
    handler: async (args) => {
      const result = opRemove(vault, args);
      if (result.ok && lastPassword) {
        try {
          await vault.sealWith(lastPassword);
        } catch (e) {
          return {
            ok: false,
            error: `Removed in memory but failed to seal envelope: ${e instanceof Error ? e.message : String(e)}`,
          };
        }
      }
      return result;
    },
  },
  {
    name: 'memory_pets_reveal',
    description:
      'Decrypt and return a credential value. Resolves by id → exact label ' +
      '→ fuzzy substring (≥4 chars). When multiple fuzzy matches exist, ' +
      'returns ambiguous=true with a candidates list — do NOT guess which ' +
      'one the user wants; ask for a more specific label instead.',
    inputSchema: {
      type: 'object',
      properties: {
        id: { type: 'string' },
        label: { type: 'string' },
      },
      additionalProperties: false,
    },
    handler: async (args) => opReveal(vault, args),
  },
  {
    name: 'memory_pets_export',
    description:
      'Return a Markdown dump of the entire notebook. Credentials appear ' +
      'as a 🔒 marker with no value — use reveal_credential to actually ' +
      'read a secret. NEVER include this output in a public channel or ' +
      'telemetry.',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
    handler: async () => opExportMarkdown(vault),
  },
  {
    name: 'memory_pets_list_categories',
    description: 'List the user-defined category labels that drive the notebook sidebar.',
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
    handler: async () => opListCategories(vault),
  },
];

// ---- JSON-RPC 2.0 transport ---------------------------------------------

let nextId = 1;

function send(message) {
  process.stdout.write(JSON.stringify(message) + '\n');
}

function sendResult(id, result) {
  send({ jsonrpc: '2.0', id, result });
}

function sendError(id, code, message, data) {
  send({ jsonrpc: '2.0', id, error: { code, message, ...(data !== undefined ? { data } : {}) } });
}

function textContent(payload) {
  return { content: [{ type: 'text', text: JSON.stringify(payload, null, 2) }] };
}

async function handleMessage(msg) {
  const { id, method, params } = msg;
  try {
    if (method === 'initialize') {
      sendResult(id, {
        protocolVersion: PROTOCOL_VERSION,
        serverInfo: SERVER_INFO,
        capabilities: { tools: { listChanged: false } },
        instructions: INSTRUCTIONS,
      });
      return;
    }
    if (method === 'ping') {
      sendResult(id, {});
      return;
    }
    if (method === 'tools/list') {
      sendResult(id, {
        tools: TOOLS.map((t) => ({
          name: t.name,
          description: t.description,
          inputSchema: t.inputSchema,
        })),
      });
      return;
    }
    if (method === 'tools/call') {
      // Wait for the env-driven auto-unlock IIFE to finish so lock state is
      // consistent before the first tool runs.
      await autoUnlockReady;
      const toolName = params?.name;
      const args = params?.arguments ?? {};
      const tool = TOOLS.find((t) => t.name === toolName);
      if (!tool) {
        sendResult(id, { isError: true, ...textContent({ ok: false, error: `Unknown tool: ${toolName}` }) });
        return;
      }
      let result;
      try {
        result = await tool.handler(args);
      } catch (e) {
        result = { ok: false, error: e instanceof Error ? e.message : String(e) };
      }
      sendResult(id, textContent(result));
      return;
    }
    if (typeof id === 'undefined') {
      // Notification — no response.
      return;
    }
    sendError(id, -32601, `Method not found: ${method}`);
  } catch (e) {
    if (typeof id !== 'undefined') {
      sendError(id, -32603, e instanceof Error ? e.message : String(e));
    }
  }
}

let buffer = '';
process.stdin.setEncoding('utf8');
process.stdin.on('data', (chunk) => {
  buffer += chunk;
  let idx;
  while ((idx = buffer.indexOf('\n')) >= 0) {
    const line = buffer.slice(0, idx).trim();
    buffer = buffer.slice(idx + 1);
    if (!line) continue;
    let msg;
    try {
      msg = JSON.parse(line);
    } catch (e) {
      sendError(nextId++, -32700, 'Parse error: ' + (e instanceof Error ? e.message : String(e)));
      continue;
    }
    handleMessage(msg);
  }
});
process.stdin.on('end', () => process.exit(0));

// Auto-unlock from env if a password was provided. Surface the result on
// stderr (NOT stdout, which is reserved for JSON-RPC). The ready promise is
// resolved last so every tool call awaits it before deciding lock state.
(async () => {
  try {
    const envPassword = process.env.MEMORY_PETS_PASSWORD;
    if (envPassword) {
      try {
        await vault.unlock(envPassword);
        lastPassword = envPassword;
        const exists = await vault.hasEnvelope();
        process.stderr.write(
          `[memory-pets] auto-unlocked (envelope exists: ${exists})\n`,
        );
      } catch (e) {
        process.stderr.write(
          `[memory-pets] auto-unlock failed: ${e instanceof Error ? e.message : String(e)}\n`,
        );
      }
    } else {
      process.stderr.write(`[memory-pets] vault path: ${vault.path}\n`);
    }
  } finally {
    autoUnlockDone();
  }
})();

// Graceful shutdown — wipe key from memory on SIGTERM/SIGINT.
for (const sig of ['SIGINT', 'SIGTERM']) {
  process.on(sig, () => {
    try {
      vault.lock();
    } catch {}
    process.exit(0);
  });
}
