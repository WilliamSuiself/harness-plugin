import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { WatchNoteRecord, WatchNoteStatus } from '../model/WatchNoteModel';

const STORE_NAME = 'watch_notes';
const KEY_NOTES = 'notes_json';

/**
 * 手表侧的本地笔记队列，独立于手机 vaultStore 存在——
 * 即使手表一直连不上手机，录音记录也不会丢，只是状态会一直停在 PENDING_SYNC，
 * 等有机会连上手机再补发。
 */
export class WatchNoteStore {
  private pref?: preferences.Preferences;
  private notes: WatchNoteRecord[] = [];

  async init(context: common.Context): Promise<void> {
    try {
      this.pref = preferences.getPreferencesSync(context, { name: STORE_NAME });
    } catch (_) {
      this.notes = [];
      return;
    }
    let raw: preferences.ValueType = '';
    try {
      raw = await this.pref.get(KEY_NOTES, '');
    } catch (_) {
      raw = '';
    }
    if (typeof raw === 'string' && raw.length > 0) {
      try {
        this.notes = JSON.parse(raw) as WatchNoteRecord[];
      } catch (_) {
        this.notes = [];
      }
    }
  }

  snapshot(): WatchNoteRecord[] {
    return [...this.notes];
  }

  async add(record: WatchNoteRecord): Promise<WatchNoteRecord[]> {
    this.notes.unshift(record);
    await this.persist();
    return this.snapshot();
  }

  async updateStatus(id: string, status: WatchNoteStatus): Promise<WatchNoteRecord[]> {
    const index = this.notes.findIndex((item) => item.id === id);
    if (index >= 0) {
      this.notes[index].status = status;
    }
    await this.persist();
    return this.snapshot();
  }

  pending(): WatchNoteRecord[] {
    return this.notes.filter((item) => item.status === WatchNoteStatus.PENDING_SYNC);
  }

  private async persist(): Promise<void> {
    if (!this.pref) {
      return;
    }
    try {
      await this.pref.put(KEY_NOTES, JSON.stringify(this.notes));
      await this.pref.flush();
    } catch (_) {
    }
  }
}

export const watchNoteStore = new WatchNoteStore();
