import http from '@ohos.net.http'

/**
 * 鸿蒙智能体云端客户端 —— MVP 第一版先用一个窄接口：
 *   - chat() 发自然语言 → 拿到结构化意图（list/upsert/remove/help），
 *     后端用 cloud-sync 远端 vault + LLM 来应答
 *   - 单端点 POST /v1/memorypets/agent，body/response 走最简 JSON
 *
 * 用户在 Settings 页配置 baseUrl + key；运行时放到 HarmonyAgentConfig（见
 * ../storage/AgentConfig.ets）。host/apikey 等敏感字段不进 vault json，
 * 进 keychain / 鸿蒙 Preferences（先放 Preferences，后续需要再升到 KeyStore）。
 *
 * 本文件只做"能跑通"的最小实现，error/retry/超时按鸿蒙 net.http 默认；
 * 真正上线前需要补：超时、重试、token 刷新协议、错误统一化等。
 */

export interface AgentReply {
  intent: 'list' | 'upsert' | 'remove' | 'reveal' | 'help'
  /** 高层中文回复，适合直接 TTS 给宠物读出来 */
  replyText: string
  /** upsert 命中时附带一个候选条目，UI 可以"一键保存" */
  candidate?: {
    label: string
    value: string
    kind: 'note' | 'credential' | 'profile' | 'work'
    tags: string[]
  }
}

export interface AgentConfig {
  baseUrl: string
  apiKey: string
  /** 用户 ID（设备唯一，由 Settings 首次打开时生成并持久化） */
  deviceId: string
}

export class HarmonyAgentClient {
  constructor(private config: AgentConfig) {}

  private url(path: string): string {
    const base = this.config.baseUrl.replace(/\/+$/, '')
    return base + path
  }

  async chat(userMessage: string): Promise<AgentReply> {
    const httpReq = http.createHttp()
    try {
      const resp = await httpReq.request(this.url('/v1/memorypets/agent'), {
        method: http.RequestMethod.POST,
        header: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer ' + this.config.apiKey,
          'X-Device-Id': this.config.deviceId
        },
        extraData: JSON.stringify({ message: userMessage })
      })
      if (resp.responseCode !== 200) {
        throw new Error('agent http ' + resp.responseCode)
      }
      const body = JSON.parse(resp.result as string) as AgentReply
      return body
    } finally {
      httpReq.destroy()
    }
  }
}
