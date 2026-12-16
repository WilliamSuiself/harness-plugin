export enum WatchNoteStatus {
  /** 音频已存本地，还没成功发给手机 */
  PENDING_SYNC = 'pending_sync',
  /** 已经发给手机，等手机转写成笔记 */
  SYNCED = 'synced'
}

export interface WatchNoteRecord {
  id: string;
  audioPath: string;
  createdAt: number;
  status: WatchNoteStatus;
}

export function createWatchNote(audioPath: string): WatchNoteRecord {
  const now = Date.now();
  return {
    id: `watch_${now}_${Math.floor(Math.random() * 100000)}`,
    audioPath,
    createdAt: now,
    status: WatchNoteStatus.PENDING_SYNC
  };
}
