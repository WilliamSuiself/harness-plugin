# MemoryPets — Mavis Plugin V1 Package

End-to-end encrypted local notebook (notes + credentials) packaged as a
**Mavis Plugin V1**. Reuses the cryptography and vault layout of the original
[MemoryPets / DSH Cordis plugin](../README.md) but re-hosts the operations
as a Model Context Protocol (MCP) stdio server so any Mavis agent can use it.

This directory is **fully independent** of the original `packages/host` code —
no files outside `mavis-plugin/` are imported or modified. You can delete the
parent MemoryPets project and this plugin still works.

## What you get

- 10 MCP tools exposed over stdio (JSON-RPC 2.0, no runtime deps):
  `memory_pets_status`, `memory_pets_unlock`, `memory_pets_setup`,
  `memory_pets_lock`, `memory_pets_list`, `memory_pets_upsert`,
  `memory_pets_remove`, `memory_pets_reveal`, `memory_pets_export`,
  `memory_pets_list_categories`.
- AES-GCM-256 vault at `~/.memory-pets/vault.json` (override with
  `MEMORY_PETS_HOME`), key derived via PBKDF2 / SHA-256 / 250 000 iterations.
- A Skill that teaches the agent the security model and when to call each tool.
- Auto-reseal after every mutation, so changes survive process restarts.

## Package contents

```
mavis-plugin/
├── .minimax-plugin/
│   └── plugin.json         # Mavis Plugin V1 manifest
├── icon.png                # category icon
├── servers.mcp.json        # stdio MCP server descriptor
├── mcp-server/             # Node ≥ 20 stdio server
│   ├── crypto.mjs          # Web Crypto facade (PBKDF2 + AES-GCM)
│   ├── vault.mjs           # envelope / snapshot model
│   ├── operations.mjs      # 5 vault operations
│   ├── server.mjs          # JSON-RPC 2.0 dispatcher, 10 tools
│   └── package.json        # private package, zero deps
└── skills/
    └── memory-pets/
        └── SKILL.md        # security model + workflow for the agent
```

## Install

The Mavis runtime auto-discovers packages under
`/Users/suiyunhai/.minimax/plugins/<name>/`. Copy the whole `mavis-plugin/`
directory to that location:

```bash
cp -R /Users/suiyunhai/coding/harness-plugin/mavis-plugin \
      /Users/suiyunhai/.minimax/plugins/memory-pets
```

(or `mv` if you no longer need the source next to the upstream MemoryPets
project — this directory is self-contained.)

After the copy, restart the Mavis desktop app (or let the auto-rescan
finish). The plugin should appear in **Settings → Plugins** as
`memory-pets` v0.1.0, enabled by default, with the 10 tools listed.

## First-run setup

1. Open a Mavis chat. The agent should now know the MemoryPets skill
   automatically.
2. Send something like: *"Set up my MemoryPets notebook with master password
   `correct horse battery staple`."*
3. The agent will call `memory_pets_unlock` and `memory_pets_setup` in that
   order, sealing an empty vault to `~/.memory-pets/vault.json`.
4. From then on, *"remember this for me..."* or *"list my notebook"* are
   one-shot requests.

## (Optional) Skip the password prompt

Set the master password in the server environment so the agent does not need
to ask. In the Mavis plugin config (Settings → Plugins → memory-pets →
MCP server env), add:

```json
{ "MEMORY_PETS_PASSWORD": "correct horse battery staple" }
```

**Security note:** this puts the password in plain text inside Mavis's
plugin config. Only do this on a personal machine you trust. For shared /
production use, leave the env empty and have the agent call
`memory_pets_unlock` interactively each session.

## Customising the storage path

Set `MEMORY_PETS_HOME` (e.g. `~/Library/Application Support/memory-pets`)
the same way. The plugin will create the directory and `vault.json` inside
it on first `setup`. Back up that file to back up your notebook.

## What this plugin does NOT include

- The Flutter mobile client — Mavis plugins are desktop-only. The Flutter
  app under `../flutter/` still works against the same envelope format
  (PBKDF2 + AES-GCM are byte-identical), so you can keep it as a
  read-compatible companion if you wish.
- The DSH Cordis pet UI and codeword gate — those are DeepSeek-Harness
  integration points, not representable in the Mavis Plugin model.
- The cloud-sync Relay server — the Mavis plugin is local-only. The on-disk
  vault is yours; backup by copying the file.

## License

Same as the parent MemoryPets project (MIT).
