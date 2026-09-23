import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'
import { Vault, vaultFromJson, vaultToJson, defaultVault } from '../model/Vault'

/**
 * 本地持久化：把整本 Vault 明文存进 Preferences KV。
 *
 * 设计决策（与 Flutter vault_blob_store.dart 对齐）：
 *   - 我们不做本地加密，跟 Flutter 一致 —— 这是"宠物管家"型随手记工具，
 *     vault 在 SharedPreferences/Preferences 里就明文存。
 *   - 云同步走我们独立的鸿蒙智能体 REST（见 ../service/HarmonyCloudClient），
 *     不复用现有 packages/cloud-sync，这里我们不存 dirty 标记，等接入
 *     鸿蒙智能体后再补。
 *
 * Preferences 里只放一个字符串键：vault_json。整个 vault 进出都通过 JSON
 * 编码，所以列表越短越好（不要太频繁 upsert）。
 */

const STORE_NAME = 'memorypets.vault'
const KEY_VAULT_JSON = 'vault_json'

export class VaultStore {
  private prefs: preferences.Preferences | null = null
  private ctx: common.UIAbilityContext | null = null

  /** 在 Ability onWindowStageCreate 里调一次 */
  async init(ctx: common.UIAbilityContext): Promise<void> {
    this.ctx = ctx
    this.prefs = await preferences.getPreferences(ctx, { name: STORE_NAME })
  }

  private requirePrefs(): preferences.Preferences {
    if (!this.prefs) {
      throw new Error('VaultStore not initialized — call init(ctx) first')
    }
    return this.prefs
  }

  async load(): Promise<Vault> {
    const prefs = this.requirePrefs()
    const raw = await prefs.getString(KEY_VAULT_JSON, '')
    if (!raw) return defaultVault()
    try {
      const parsed = JSON.parse(raw) as Record<string, Object>
      return vaultFromJson(parsed)
    } catch (_) {
      return defaultVault()
    }
  }

  async save(vault: Vault): Promise<void> {
    const prefs = this.requirePrefs()
    const json = vaultToJson(vault)
    await prefs.putString(KEY_VAULT_JSON, JSON.stringify(json))
    await prefs.flush()
  }

  async clear(): Promise<void> {
    const prefs = this.requirePrefs()
    await prefs.putString(KEY_VAULT_JSON, '')
    await prefs.flush()
  }
}

/**
 * 单例容器（ArkTS 没有顶层服务容器，先放一个简单的 AppStorage 即可）。
 * 真正的 UI 状态应该在页面里用 @State/@StorageLink；这个 store 只负责
 * 数据持久化 + 跨页面的"取最新 vault"动作。
 */
let _instance: VaultStore | null = null

export function getVaultStore(): VaultStore {
  if (!_instance) {
    _instance = new VaultStore()
  }
  return _instance
}
