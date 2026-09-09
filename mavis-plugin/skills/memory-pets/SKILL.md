---
name: memory-pets
description: Use the MemoryPets encrypted notebook to persist notes, profiles, and credentials for the current user. Trigger when the user asks to remember, save, look up, reveal, or export a personal item ("记住这个", "记一下", "存进笔记本", "查一下我的 xxx", "reveal my API key", "export my notebook"). Do NOT use for code secrets, project files, or anything that belongs in version control — MemoryPets is a personal vault, not a config store.
---

# MemoryPets Skill

MemoryPets is the user's end-to-end encrypted local notebook. It exposes 10 MCP tools (`memory_pets_*`). The plugin ships them via the `memory-pets` MCP server configured in `servers.mcp.json`.

## When to use

Use this Skill when the user wants to:

- Save a piece of personal information that should outlive the current chat (note, todo, idea, profile line, credential).
- Look up something they previously stored.
- Reveal a credential that was stored as `kind=credential` (default hidden from `list`).
- Export the full notebook for backup.
- Check whether the vault is locked.

Do **not** use this Skill for:

- Project config, API keys used by the project itself, file paths in the workspace — those belong in the project's source / `.env`, not a personal vault.
- Anything the user has not explicitly asked to remember.
- Wholesale copying of an entire database or document; the vault is for short, named items.

## Security model — read this first

- The vault is **AES-GCM-256** encrypted, key derived via **PBKDF2 (250 000 iterations, SHA-256)** from a master password the user supplies at unlock time. The password is **never** stored.
- The on-disk file at `~/.memory-pets/vault.json` (overridable via `MEMORY_PETS_HOME`) contains only the envelope (salt + iv + ciphertext). Reading it without the password yields nothing useful.
- All tools except `memory_pets_reveal` treat credentials as opaque — the value is projected to `"<HIDDEN>"` everywhere. **Never** try to recover a credential from `list` output; always go through `memory_pets_reveal`.
- The master password is held only in the MCP server's process memory until `memory_pets_lock` is called or the process exits. Stderr log lines may include a brief unlock status but never the password itself.
- Treat the password like a credit card PIN. If the user pastes it into chat, the agent should:
  1. Not echo it back in any visible output.
  2. Pass it directly to the `password` argument of the next tool call.
  3. Optionally suggest the user clear the chat scrollback after unlocking.

## Entry kinds

| Kind | Use for | Behavior |
| --- | --- | --- |
| `note` | Default for everything: todos, ideas, family items, plans, long snippets. Plaintext value is always returned by `list`. | New saves should default to this kind. |
| `credential` | Secrets: API keys, account passwords, phone numbers the user wants to retrieve later. | Value is `<HIDDEN>` in `list`; only `memory_pets_reveal` returns the plaintext. |
| `profile` / `work` | Legacy. Read-only — accept on load but do not create new entries with these kinds. | Same visibility rules as `note`. |

If the user says "remember this for me" without specifying, default to `note` unless the content is clearly a secret (looks like a token, key, password, or the user says "save my password / API key").

## Recommended flow

1. **Check status first** if you're not sure whether the vault is unlocked:

   ```
   memory_pets_status → { isUnlocked, hasEnvelope, path }
   ```

2. **First run (no envelope yet)**:
   - `memory_pets_unlock` with the master password — this derives a fresh key on an empty snapshot.
   - `memory_pets_setup` with the same password — this seals the empty vault to disk.
   - The user is now ready to add entries.

3. **Returning user**:
   - `memory_pets_unlock` with the master password — decrypts the existing envelope.
   - Proceed with `list` / `upsert` / `remove` / `reveal` as needed.

4. **When the user is done** (e.g. "lock the vault" or before the session ends), call `memory_pets_lock` to clear the in-memory key.

## Common operations

### Save a note

```
memory_pets_upsert({ kind: "note", label: "pick up dry cleaning", value: "Tue 4pm", tags: ["personal"] })
```

If an entry with the same `(kind, label)` already exists, this updates it in place. Otherwise it creates a new one. Tags also auto-register as categories.

### Save a credential

```
memory_pets_upsert({
  kind: "credential",
  label: "github-pat",
  value: "ghp_...",
  hint: "Personal GitHub fine-grained token, scope: repo"
})
```

The value is **never** shown by `list` again — only by `memory_pets_reveal`. Confirm to the user that the secret was stored, and remind them they will need to use `reveal` to retrieve it later.

### Find a note

```
memory_pets_list({ kind: "note" })
```

This returns every `note` entry. If the user is looking for a specific item, scan the result for matching labels before deciding to `reveal` or read it directly.

### Reveal a credential

Only when the user explicitly asks for a stored secret.

```
memory_pets_reveal({ label: "github-pat" })
```

- If `ambiguous: true` is returned, the label matched multiple credentials. **Do not guess** — list the candidates and ask the user to disambiguate.
- If `found: false` is returned, tell the user that no credential by that label exists; suggest `memory_pets_list({ kind: "credential" })` to see what they have.
- If `locked: true` is returned, the vault is locked — ask the user for the master password and call `memory_pets_unlock` first.

### Delete

```
memory_pets_remove({ label: "pick up dry cleaning" })
```

For credentials, pass `confirmKind: "credential"` to prevent accidentally removing a note that happens to share a label substring.

## When NOT to call reveal

Reveal is expensive (decreases the surface area of secrets in logs) and noisy. Do not call it for:

- Routine `list` operations — credentials are already hidden.
- Sanity checks ("did I store this?") — call `list({ kind: "credential" })` instead.
- Anything where the user has not asked for the value.

## Failure modes

| Symptom | Likely cause | Action |
| --- | --- | --- |
| `Wrong master password.` | Bad password. | Tell the user, ask again. Do not retry with variations. |
| `Vault is locked.` on any operation | The agent forgot to call `unlock` first. | Call `memory_pets_unlock` with the password. |
| `Vault envelope already exists.` on `setup` | `force: true` was not passed, but envelope exists. | Either call `setup` with `force: true` (DESTRUCTIVE — confirm with user) or skip setup and just `unlock`. |
| `Multiple credentials match the label; please specify exactly.` | Fuzzy match hit multiple credentials. | List candidates, ask the user which one. |
| `Vault file is not valid JSON.` / `Vault payload corrupted.` | On-disk file got truncated or modified outside the plugin. | Surface to the user; do not try to repair automatically. Suggest restoring from a known-good backup if one exists. |

## Boundaries

- This Skill does not cover cloud sync. The original MemoryPets plugin has a separate Relay server for multi-device sync; the Mavis Plugin keeps storage local-only for now.
- No mobile / no floating pet UI / no DSH-specific Cordis integration. Those parts of the upstream project are not representable in the Mavis Plugin model.
- No automatic codeword / intent parsing. The agent decides when to call which tool based on the user's actual request.
