import { preferences } from '@kit.ArkData'
import { common } from '@kit.AbilityKit'
import { HarmonyAgentClient } from '../service/HarmonyCloudClient'

/**
 * 鸿蒙智能体配置（baseUrl / apiKey / deviceId）。deviceId 在用户首次打开
 * Settings 时自动生成并永久存住；key 显示为密文（obscureText），仅在
 * 保存时落盘。
 */

const STORE_NAME = 'memorypets.agent'
const KEY_BASE_URL = 'base_url'
const KEY_API_KEY = 'api_key'
const KEY_DEVICE_ID = 'device_id'

export class AgentConfigStore {
  private prefs: preferences.Preferences | null = null

  async init(ctx: common.UIAbilityContext): Promise<void> {
    this.prefs = await preferences.getPreferences(ctx, { name: STORE_NAME })
  }

  private require(): preferences.Preferences {
    if (!this.prefs) throw new Error('AgentConfigStore not initialized')
    return this.prefs
  }

  async load(): Promise<{ baseUrl: string, apiKey: string, deviceId: string }> {
    const prefs = this.require()
    const baseUrl = await prefs.getString(KEY_BASE_URL, '')
    const apiKey = await prefs.getString(KEY_API_KEY, '')
    let deviceId = await prefs.getString(KEY_DEVICE_ID, '')
    if (!deviceId) {
      deviceId = generateDeviceId()
      await prefs.putString(KEY_DEVICE_ID, deviceId)
      await prefs.flush()
    }
    return { baseUrl, apiKey, deviceId }
  }

  async setBaseUrl(value: string): Promise<void> {
    const prefs = this.require()
    await prefs.putString(KEY_BASE_URL, value)
    await prefs.flush()
  }

  async setApiKey(value: string): Promise<void> {
    const prefs = this.require()
    await prefs.putString(KEY_API_KEY, value)
    await prefs.flush()
  }
}

/** "1" + 8 位 unix 秒 + 4 位设备标识字符 —— 弱 deviceId，足够区分"同账号多端"。 */
function generateDeviceId(): string {
  const t = Math.floor(Date.now() / 1000).toString(36)
  const r = Math.floor(Math.random() * 0xffff).toString(36).padStart(4, '0')
  return 'hm-' + t + '-' + r
}

let _configStore: AgentConfigStore | null = null
export function getAgentConfigStore(): AgentConfigStore {
  if (!_configStore) _configStore = new AgentConfigStore()
  return _configStore
}

/** 工厂：拿到当前配置，装一个能用的 client；任何字段空都返回 null（让 UI 走本地降级）。 */
export async function tryBuildHarmonyAgent(ctx: common.UIAbilityContext): Promise<HarmonyAgentClient | null> {
  const store = getAgentConfigStore()
  await store.init(ctx)
  const c = await store.load()
  if (!c.baseUrl || !c.apiKey) return null
  return new HarmonyAgentClient(c)
}
