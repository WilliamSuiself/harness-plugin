import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import resourceManager from '@ohos.resourceManager';
import util from '@ohos.util';
import {
  HarmonyAgentConfig,
  DEFAULT_HARMONY_AGENT_CONFIG
} from './HarmonyAgentService';

const STORE_NAME = 'memorypets_agent_config';
const KEY_AGENT_ID = 'agent_id';
const KEY_ENDPOINT = 'endpoint';

interface AgcOauth {
  client_id?: string;
  client_secret?: string;
}

interface AgcFile {
  oauth_client?: AgcOauth;
  client?: AgcOauth;
}

interface AgentConfigInput {
  endpoint: string;
  agentId: string;
}

export class AgentConfigStore {
  private pref: preferences.Preferences | undefined = undefined;
  private cachedAgc: AgcFile | undefined = undefined;

  async init(context: common.UIAbilityContext): Promise<void> {
    try {
      this.pref = preferences.getPreferencesSync(context, { name: STORE_NAME });
    } catch (_) {
      this.pref = undefined;
    }
    try {
      const mgr = context.resourceManager as resourceManager.ResourceManager;
      const data: Uint8Array = await mgr.getRawFileContent('agconnect-services.json');
      const decoder = new util.TextDecoder('utf-8');
      const text = decoder.decodeToString(data);
      this.cachedAgc = JSON.parse(text) as AgcFile;
    } catch (_) {
      this.cachedAgc = undefined;
    }
  }

  async load(): Promise<HarmonyAgentConfig> {
    const oauth: AgcOauth | undefined =
      this.cachedAgc?.oauth_client?.client_id && this.cachedAgc?.oauth_client?.client_secret
        ? this.cachedAgc.oauth_client
        : this.cachedAgc?.client;

    let agentId = DEFAULT_HARMONY_AGENT_CONFIG.agentId;
    let endpoint = DEFAULT_HARMONY_AGENT_CONFIG.endpoint;

    if (this.pref) {
      try {
        const storedAgent = await this.pref.get(KEY_AGENT_ID, '');
        const storedEndpoint = await this.pref.get(KEY_ENDPOINT, '');
        if (typeof storedAgent === 'string' && storedAgent.length > 0) {
          agentId = storedAgent;
        }
        if (typeof storedEndpoint === 'string') {
          endpoint = storedEndpoint;
        }
      } catch (_) {
      }
    }

    return {
      endpoint,
      token: DEFAULT_HARMONY_AGENT_CONFIG.token,
      agentId,
      oauthClientId: oauth?.client_id ?? DEFAULT_HARMONY_AGENT_CONFIG.oauthClientId,
      oauthClientSecret: oauth?.client_secret ?? DEFAULT_HARMONY_AGENT_CONFIG.oauthClientSecret,
      tokenEndpoint: DEFAULT_HARMONY_AGENT_CONFIG.tokenEndpoint
    };
  }

  async save(input: AgentConfigInput): Promise<void> {
    if (!this.pref) {
      return;
    }
    try {
      await this.pref.put(KEY_AGENT_ID, input.agentId);
      await this.pref.put(KEY_ENDPOINT, input.endpoint);
      await this.pref.flush();
    } catch (_) {
    }
  }

  hasAgcCredentials(): boolean {
    if (!this.cachedAgc) {
      return false;
    }
    const oauth: AgcOauth | undefined =
      this.cachedAgc.oauth_client?.client_id && this.cachedAgc.oauth_client?.client_secret
        ? this.cachedAgc.oauth_client
        : this.cachedAgc.client;
    return !!(oauth?.client_id && oauth?.client_secret);
  }
}

export const agentConfigStore = new AgentConfigStore();
