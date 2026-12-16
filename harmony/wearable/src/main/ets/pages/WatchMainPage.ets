import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { watchVoiceService } from '../services/WatchVoiceService';
import { watchSyncService } from '../services/WatchSyncService';
import { watchNoteStore } from '../services/WatchNoteStore';
import { WatchNoteRecord, WatchNoteStatus, createWatchNote } from '../model/WatchNoteModel';
import { WatchPetAnimator, WatchPetMood } from '../components/WatchPetAnimator';

const TAG = 'WatchMainPage';

@Entry
@Component
struct WatchMainPage {
  @State private notes: WatchNoteRecord[] = [];
  @State private statusText: string = '按住说话';
  @State private isRecording: boolean = false;
  @State private busy: boolean = false;

  aboutToAppear(): void {
    this.notes = watchNoteStore.snapshot();
  }

  private getContext(): common.UIAbilityContext {
    return this.getUIContext().getHostContext() as common.UIAbilityContext;
  }

  private async handlePressStart(): Promise<void> {
    if (this.isRecording || this.busy) {
      return;
    }
    try {
      await watchVoiceService.start();
      this.isRecording = true;
      this.statusText = '录音中…松开结束';
    } catch (err) {
      hilog.error(0x0000, TAG, 'start recording failed: %{public}s', JSON.stringify(err));
      this.statusText = '录音启动失败，按住说话';
    }
  }

  private async handlePressEnd(): Promise<void> {
    if (!this.isRecording) {
      return;
    }
    this.isRecording = false;
    this.busy = true;
    this.statusText = '处理中…';
    try {
      const context = this.getContext();
      const result = await watchVoiceService.stop(context.filesDir);
      if (!result) {
        this.statusText = '没有录到声音，按住说话';
        return;
      }
      const note = createWatchNote(result.filePath);
      this.notes = await watchNoteStore.add(note);

      const sent = await watchSyncService.sendAudioFile(context, result.filePath);
      if (sent) {
        this.notes = await watchNoteStore.updateStatus(note.id, WatchNoteStatus.SYNCED);
        this.statusText = '已发送到手机，按住说话';
      } else {
        this.statusText = '手机未连接，已存本地，按住说话';
      }
    } catch (err) {
      hilog.error(0x0000, TAG, 'handlePressEnd failed: %{public}s', JSON.stringify(err));
      this.statusText = '处理失败，按住说话';
    } finally {
      this.busy = false;
    }
  }

  private async retrySync(note: WatchNoteRecord): Promise<void> {
    if (note.status === WatchNoteStatus.SYNCED) {
      return;
    }
    const context = this.getContext();
    const sent = await watchSyncService.sendAudioFile(context, note.audioPath);
    if (sent) {
      this.notes = await watchNoteStore.updateStatus(note.id, WatchNoteStatus.SYNCED);
    }
  }

  private statusLabel(note: WatchNoteRecord): string {
    return note.status === WatchNoteStatus.SYNCED ? '已发送' : '待同步';
  }

  private formatTime(ts: number): string {
    const d = new Date(ts);
    const hour = `${d.getHours()}`.padStart(2, '0');
    const minute = `${d.getMinutes()}`.padStart(2, '0');
    return `${hour}:${minute}`;
  }

  build() {
    Column({ space: 10 }) {
      Text('宠物笔记')
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFF')

      Text(this.statusText)
        .fontSize(12)
        .fontColor('#AAAAAA')
        .textAlign(TextAlign.Center)
        .maxLines(2)

      WatchPetAnimator({ mood: this.isRecording ? WatchPetMood.RUNNING : WatchPetMood.RIDING })
        .width(64)
        .height(64)

      Stack() {
        Circle({ width: 92, height: 92 })
          .fill(this.isRecording ? '#E25555' : '#3A6EA5')
        Text(this.isRecording ? '松开' : '按住\n说话')
          .fontSize(14)
          .fontColor('#FFFFFF')
          .textAlign(TextAlign.Center)
      }
      .width(92)
      .height(92)
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) {
          this.handlePressStart();
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.handlePressEnd();
        }
      })

      List({ space: 6 }) {
        ForEach(this.notes, (note: WatchNoteRecord) => {
          ListItem() {
            Row() {
              Text(this.formatTime(note.createdAt))
                .fontSize(11)
                .fontColor('#CCCCCC')
              Blank()
              Text(this.statusLabel(note))
                .fontSize(11)
                .fontColor(note.status === WatchNoteStatus.SYNCED ? '#4CAF50' : '#E2A355')
            }
            .width('100%')
            .onClick(() => {
              this.retrySync(note);
            })
          }
        }, (note: WatchNoteRecord) => note.id)
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#000000')
    .padding(10)
    .justifyContent(FlexAlign.Start)
    .alignItems(HorizontalAlign.Center)
  }
}
