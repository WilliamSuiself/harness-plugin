import { common, AgentExtensionAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { appBootstrap } from '../services/AppBootstrap';
import { vaultStore } from '../services/VaultStore';
import { reminderService } from '../services/ReminderService';
import { localRagService } from '../services/LocalRagService';
import { Entry, EntryKind, createEntry } from '../model/EntryModel';
import { RetrievedNote } from '../model/ChatModel';

interface A2ARequest {
  skill?: string;
  text?: string;
  content?: string;
  when?: string;
  whenTs?: number;
  query?: string;
}

interface A2AResponse {
  ok: boolean;
  message: string;
  intent?: string;
  hits?: RetrievedNote[];
  error?: string;
}

export default class MemoryPetsAgentAbility extends AgentExtensionAbility {
  private proxy: common.AgentHostProxy | null = null;

  onCreate(want: Want): void {
    hilog.info(0x0000, 'Agent', 'MemoryPetsAgentAbility onCreate');
    // 默认跟 EntryAbility 同进程，所以这里用的是同一份 vaultStore/
    // reminderService 单例——云端智能体写的笔记、设的提醒，和用户在
    // MainPage 里手动操作的是同一份数据，不会出现"两份账本对不上"的问题。
    // 具体谁先初始化取决于系统先拉起哪个 Ability（用户先开 App，还是小艺
    // 先唤起这个 agent 扩展），appBootstrap.ensureInit 保证只会真正
    // init() 一次，另一边只是 await 同一个 Promise。
    appBootstrap.ensureInit(this.context);
  }

  onConnect(want: Want, proxy: common.AgentHostProxy): void {
    hilog.info(0x0000, 'Agent', 'onConnect from %{public}s', want.bundleName ?? 'unknown');
    this.proxy = proxy;
  }

  onDisconnect(): void {
    hilog.info(0x0000, 'Agent', 'onDisconnect');
    this.proxy = null;
  }

  onAuth(proxy: common.AgentHostProxy, _handshakeData: string): void {
    hilog.info(0x0000, 'Agent', 'onAuth, pass through');
    try {
      proxy.authorize('auth_ok');
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      hilog.error(0x0000, 'Agent', 'authorize failed: %{public}s', msg);
    }
  }

  async onData(proxy: common.AgentHostProxy, data: string): Promise<void> {
    hilog.info(0x0000, 'Agent', 'onData: %{public}s', data);
    let resp: A2AResponse;
    try {
      const req = JSON.parse(data) as A2ARequest;
      resp = await this.handle(req);
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      hilog.error(0x0000, 'Agent', 'onData parse/handle failed: %{public}s', msg);
      resp = { ok: false, message: '处理失败', error: msg };
    }
    try {
      proxy.sendData(JSON.stringify(resp));
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      hilog.error(0x0000, 'Agent', 'sendData failed: %{public}s', msg);
    }
  }

  private async handle(req: A2ARequest): Promise<A2AResponse> {
    await appBootstrap.whenReady();

    const skill = (req.skill ?? '').toLowerCase();
    const text = (req.text ?? req.content ?? '').trim();

    if (skill === 'save_note' || (skill === '' && text.length > 0)) {
      return await this.saveNote(text);
    }
    if (skill === 'set_reminder') {
      return await this.setReminder(text, req.when, req.whenTs);
    }
    if (skill === 'query_notes') {
      const query = (req.query ?? text).trim();
      return this.queryNotes(query);
    }
    return { ok: false, message: '未知指令', intent: skill.length > 0 ? skill : 'unknown' };
  }

  private async saveNote(text: string): Promise<A2AResponse> {
    if (text.length === 0) {
      return { ok: false, message: '笔记内容为空', intent: 'save_note' };
    }
    const label = text.length > 30 ? `${text.substring(0, 30)}…` : text;
    const entry: Entry = createEntry(label, text, EntryKind.NOTE);
    entry.tags = ['agent'];
    try {
      await vaultStore.upsert(entry);
      hilog.info(0x0000, 'Agent', 'saved note id=%{public}s', entry.id);
      return {
        ok: true,
        message: `✓ 已记下：${label}`,
        intent: 'save_note'
      };
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      return { ok: false, message: `保存笔记失败：${msg}`, intent: 'save_note' };
    }
  }

  private async setReminder(text: string, when?: string, whenTs?: number): Promise<A2AResponse> {
    if (!text) {
      return { ok: false, message: '提醒内容为空', intent: 'set_reminder' };
    }
    let ts: number = 0;
    if (typeof whenTs === 'number' && whenTs > 0) {
      ts = whenTs;
    } else if (when) {
      ts = this.parseClock(when);
    }
    if (ts <= 0) {
      return { ok: false, message: '无法解析提醒时间，请传 HH:mm 或 whenTs', intent: 'set_reminder' };
    }
    try {
      const item = reminderService.schedule(text, ts);
      hilog.info(0x0000, 'Agent', 'scheduled reminder id=%{public}s at %{public}d', item.id, item.when);
      return {
        ok: true,
        message: `✓ 提醒已设：${this.formatWhen(ts)} ${text}`,
        intent: 'set_reminder'
      };
    } catch (err) {
      const msg = err instanceof Error ? err.message : String(err);
      return { ok: false, message: `设置提醒失败：${msg}`, intent: 'set_reminder' };
    }
  }

  private queryNotes(query: string): A2AResponse {
    if (query.length === 0) {
      return { ok: false, message: '查询关键词为空', intent: 'query_notes' };
    }
    const entries = vaultStore.snapshot().entries;
    const hits: RetrievedNote[] = localRagService.retrieve(query, entries, 5);
    if (hits.length === 0) {
      return {
        ok: true,
        message: '本地没有相关记录',
        intent: 'query_notes',
        hits
      };
    }
    const summary = hits.map((h) => h.summary).join('；');
    return {
      ok: true,
      message: `本地命中 ${hits.length} 条：${summary}`,
      intent: 'query_notes',
      hits
    };
  }

  private parseClock(text: string): number {
    const match = text.match(/(\d{1,2})[:：](\d{2})/);
    if (!match) {
      return 0;
    }
    const hour = Number(match[1]);
    const minute = Number(match[2]);
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) {
      return 0;
    }
    const now = new Date();
    const target = new Date(now.getFullYear(), now.getMonth(), now.getDate(), hour, minute, 0, 0);
    if (target.getTime() <= now.getTime()) {
      target.setDate(target.getDate() + 1);
    }
    return target.getTime();
  }

  private formatWhen(ts: number): string {
    const d = new Date(ts);
    const month = `${d.getMonth() + 1}`.padStart(2, '0');
    const day = `${d.getDate()}`.padStart(2, '0');
    const hour = `${d.getHours()}`.padStart(2, '0');
    const minute = `${d.getMinutes()}`.padStart(2, '0');
    return `${month}-${day} ${hour}:${minute}`;
  }
}
