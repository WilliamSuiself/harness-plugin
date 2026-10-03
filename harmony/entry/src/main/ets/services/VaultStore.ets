import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { createEmptyVault, Entry, Vault } from '../model/EntryModel';

const STORE_NAME = 'memorypets_vault';
const KEY_VAULT = 'vault_json';

export class VaultStore {
  private pref?: preferences.Preferences;
  private vault: Vault = createEmptyVault();

  async init(context: common.UIAbilityContext): Promise<void> {
    try {
      this.pref = preferences.getPreferencesSync(context, { name: STORE_NAME });
    } catch (_) {
      this.vault = createEmptyVault();
      return;
    }
    let raw: preferences.ValueType = '';
    try {
      raw = await this.pref.get(KEY_VAULT, '');
    } catch (_) {
      raw = '';
    }
    if (typeof raw === 'string' && raw.length > 0) {
      try {
        const parsed = JSON.parse(raw) as Vault;
        this.vault = {
          version: parsed.version ?? 1,
          entries: parsed.entries ?? [],
          categories: parsed.categories ?? createEmptyVault().categories,
          tombstones: parsed.tombstones ?? []
        };
      } catch (_) {
        this.vault = createEmptyVault();
      }
    }
  }

  snapshot(): Vault {
    return {
      version: this.vault.version,
      entries: [...this.vault.entries],
      categories: [...this.vault.categories],
      tombstones: [...this.vault.tombstones]
    };
  }

  async upsert(entry: Entry): Promise<Vault> {
    const now = Date.now();
    const normalized: Entry = {
      id: entry.id,
      kind: entry.kind,
      label: entry.label,
      value: entry.value,
      tags: entry.tags,
      dueDate: entry.dueDate,
      hint: entry.hint,
      updatedAt: now,
      createdAt: entry.createdAt > 0 ? entry.createdAt : now
    };
    const index = this.vault.entries.findIndex((item) => item.id === normalized.id);
    if (index >= 0) {
      this.vault.entries[index] = normalized;
    } else {
      this.vault.entries.unshift(normalized);
    }
    await this.persist();
    return this.snapshot();
  }

  async remove(id: string): Promise<Vault> {
    const deletedAt = Date.now();
    this.vault.entries = this.vault.entries.filter((item) => item.id !== id);
    this.vault.tombstones = this.vault.tombstones.concat([{ id, deletedAt }]);
    await this.persist();
    return this.snapshot();
  }

  async persist(): Promise<void> {
    if (!this.pref) {
      return;
    }
    try {
      await this.pref.put(KEY_VAULT, JSON.stringify(this.vault));
      await this.pref.flush();
    } catch (_) {
    }
  }
}

export const vaultStore = new VaultStore();
