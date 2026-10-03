import http from '@ohos.net.http';
import { ChatBubble, AgentReply, RetrievedNote } from '../model/ChatModel';

export interface HarmonyAgentConfig {
  endpoint: string;
  token: string;
  agentId: string;
  oauthClientId: string;
  oauthClientSecret: string;
  tokenEndpoint: string;
}

interface AgentHistoryMessage {
  role: string;
  content: string;
}

interface HarmonyAgentRequestPayload {
  agentId: string;
  message: string;
  history: AgentHistoryMessage[];
  localContext: RetrievedNote[];
}

interface HarmonyAgentPayload {
  content?: string;
  reply?: string;
  text?: string;
  model?: string;
  intent?: string;
  title?: string;
  when?: string;
}

export class HarmonyAgentService {
  private config: HarmonyAgentConfig = {
    endpoint: '',
    token: '',
    agentId: '',
    oauthClientId: '',
    oauthClientSecret: '',
    tokenEndpoint: 'https://oauth-login.cloud.huawei.com/oauth2/v3/token'
  };

  private cachedToken: string = '';
  private cachedTokenExpiresAt: number = 0;

  updateConfig(config: HarmonyAgentConfig): void {
    this.config = config;
    this.cachedToken = '';
    this.cachedTokenExpiresAt = 0;
  }

  private async fetchAccessToken(): Promise<string> {
    if (this.cachedToken && Date.now() < this.cachedTokenExpiresAt) {
      return this.cachedToken;
    }
    if (!this.config.oauthClientId || !this.config.oauthClientSecret) {
      throw new Error('未配置 oauthClientId / oauthClientSecret，无法获取访问令牌');
    }
    const request = http.createHttp();
    const body =
      `grant_type=client_credentials&client_id=${encodeURIComponent(this.config.oauthClientId)}` +
      `&client_secret=${encodeURIComponent(this.config.oauthClientSecret)}`;
    let response: http.HttpResponse;
    try {
      response = await request.request(this.config.tokenEndpoint, {
        method: http.RequestMethod.POST,
        header: {
          'Content-Type': 'application/x-www-form-urlencoded'
        },
        extraData: body
      });
    } finally {
      request.destroy();
    }
    if (response.responseCode < 200 || response.responseCode >= 300) {
      throw new Error(`AGC 获取 token 失败：HTTP ${response.responseCode}`);
    }
    const raw = typeof response.result === 'string' ? response.result : '';
    let payload: Record<string, Object> = {};
    try {
      payload = JSON.parse(raw) as Record<string, Object>;
    } catch (_) {
      throw new Error(`AGC token 响应不是 JSON：${raw}`);
    }
    const accessToken = (payload['access_token'] ?? payload['accessToken']) as string | undefined;
    const expiresIn = Number(payload['expires_in'] ?? payload['expiresIn'] ?? 3600);
    if (!accessToken) {
      throw new Error('AGC 响应中找不到 access_token');
    }
    this.cachedToken = accessToken;
    this.cachedTokenExpiresAt = Date.now() + Math.max(60, expiresIn - 60) * 1000;
    return accessToken;
  }

  async chat(userMessage: string, history: ChatBubble[], retrievedNotes: RetrievedNote[]): Promise<AgentReply> {
    if (!this.config.endpoint) {
      const contextHint = retrievedNotes.length > 0
        ? `\n\n我本轮参考了 ${retrievedNotes.length} 条本地笔记。你接入鸿蒙云智能体后，这里会替换成真实回复。`
        : '\n\n鸿蒙云智能体接口还没配置，现在先用本地占位回复。';
      return {
        content: `我收到啦：${userMessage}${contextHint}`,
        model: 'harmony-agent-placeholder',
        retrievedNotes
      };
    }

    let accessToken = this.config.token;
    if (!accessToken && this.config.oauthClientId) {
      accessToken = await this.fetchAccessToken();
    }

    const request = http.createHttp();
    const historyMessages: AgentHistoryMessage[] = history.map((item) => {
      const message: AgentHistoryMessage = {
        role: item.role,
        content: item.text
      };
      return message;
    });
    const payload: HarmonyAgentRequestPayload = {
      agentId: this.config.agentId,
      message: userMessage,
      history: historyMessages,
      localContext: retrievedNotes
    };
    let response: http.HttpResponse;
    try {
      response = await request.request(this.config.endpoint, {
        method: http.RequestMethod.POST,
        header: {
          'Content-Type': 'application/json',
          'Authorization': accessToken ? `Bearer ${accessToken}` : ''
        },
        extraData: JSON.stringify(payload)
      });
    } finally {
      request.destroy();
    }

    if (response.responseCode < 200 || response.responseCode >= 300) {
      throw new Error(`鸿蒙云智能体 HTTP ${response.responseCode}`);
    }

    const raw = typeof response.result === 'string' ? response.result : '';
    let data: HarmonyAgentPayload = {};
    try {
      data = JSON.parse(raw) as HarmonyAgentPayload;
    } catch (_) {
      data = {
        content: raw
      };
    }
    const content = data.content ?? data.reply ?? data.text ?? '';
    return {
      content: content.length > 0 ? content : '智能体返回为空',
      model: data.model ?? 'harmony-agent',
      retrievedNotes
    };
  }
}

export const harmonyAgentService = new HarmonyAgentService();