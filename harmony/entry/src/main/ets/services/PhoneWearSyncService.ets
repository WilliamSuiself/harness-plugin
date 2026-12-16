import { wearEngine } from '@kit.WearEngine';
import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { speechRecognizer } from '@kit.CoreSpeechKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { appBootstrap } from './AppBootstrap';
import { vaultStore } from './VaultStore';
import { createEntry, EntryKind } from '../model/EntryModel';

const TAG = 'PhoneWearSync';

/** 手表和手机是同一个 App、同一套签名证书打包出来的，fingerprint 双端一致。 */
const PEER_BUNDLE_NAME = 'com.memorypets.suiyunhai';
const PEER_APP_FINGERPRINT = 'DF21A3C09F7954579305F85C64F80CAD86F79853EE3A887C1DEC95D218DF3A37';

/**
 * 手机侧监听手表发来的录音文件：收到后用 CoreSpeechKit 转写成文字，
 * 再写进和 App 内手动记笔记完全同一份 vaultStore——用户在手表上说的话，
 * 回到手机就能在"笔记"页直接看到。
 *
 * Wear Engine 服务审批通过之前，这里的调用会抛 1008500004，
 * 直接吞掉即可：手表侧会把录音存在本地，等审批通过、重新安装后自动补发。
 */
class PhoneWearSyncService {
  private started = false;

  async start(context: common.UIAbilityContext): Promise<void> {
    if (this.started) {
      return;
    }
    if (!canIUse('SystemCapability.Health.WearEngine')) {
      hilog.info(0x0000, TAG, 'WearEngine syscap not available on this device');
      return;
    }
    try {
      const deviceClient = wearEngine.getDeviceClient(context);
      const devices = await deviceClient.getConnectedDevices();
      const watch = devices.find((d) => d.category === wearEngine.DeviceCategory.WATCH);
      if (!watch) {
        hilog.info(0x0000, TAG, 'no watch connected yet, will not register receiver this launch');
        return;
      }
      const p2pClient = wearEngine.getP2pClient(context);
      const appParam: wearEngine.P2pAppParam = {
        remoteApp: { bundleName: PEER_BUNDLE_NAME, fingerprint: PEER_APP_FINGERPRINT }
      };
      await p2pClient.registerFileReceiver(watch.randomId, appParam, (p2pFile: wearEngine.P2pFile) => {
        this.handleIncomingFile(p2pFile).catch((err: BusinessError) => {
          hilog.error(0x0000, TAG, 'handleIncomingFile failed: %{public}s', err.message ?? String(err));
        });
      });
      this.started = true;
      hilog.info(0x0000, TAG, 'registered watch file receiver, watch=%{public}s', watch.name ?? '');
    } catch (err) {
      const e = err as BusinessError;
      hilog.warn(0x0000, TAG, 'start failed (code=%{public}d): %{public}s', e.code ?? -1, e.message ?? String(err));
    }
  }

  private async handleIncomingFile(p2pFile: wearEngine.P2pFile): Promise<void> {
    await appBootstrap.whenReady();
    let text = '';
    try {
      text = await this.transcribePcmFile(p2pFile.file);
    } finally {
      try {
        fileIo.closeSync(p2pFile.file);
      } catch (_) {
      }
    }
    const trimmed = text.trim();
    if (trimmed.length === 0) {
      hilog.warn(0x0000, TAG, 'empty transcription result from watch audio');
      return;
    }
    const label = trimmed.length > 30 ? `${trimmed.substring(0, 30)}…` : trimmed;
    const entry = createEntry(label, trimmed, EntryKind.NOTE);
    entry.tags = ['watch'];
    await vaultStore.upsert(entry);
    hilog.info(0x0000, TAG, 'watch note saved, entryId=%{public}s', entry.id);
  }

  /** 手表发来的是 16kHz / 单声道 / 16bit 的裸 PCM 文件，直接喂给 CoreSpeechKit。 */
  private transcribePcmFile(file: fileIo.File): Promise<string> {
    return new Promise<string>((resolve, reject) => {
      if (!canIUse('SystemCapability.AI.SpeechRecognizer')) {
        reject(new Error('speech recognizer syscap not available'));
        return;
      }
      const sessionId = `watch_${Date.now()}`;
      speechRecognizer.createEngine(
        { language: 'zh-CN', online: 1, extraParams: { locate: 'CN', recognizerMode: 'long' } },
        (err: BusinessError, engine: speechRecognizer.SpeechRecognitionEngine) => {
          if (err) {
            reject(err);
            return;
          }
          let finalText = '';
          engine.setListener({
            onStart: () => {
            },
            onEvent: () => {
            },
            onResult: (sid: string, result: speechRecognizer.SpeechRecognitionResult) => {
              if (result.result) {
                finalText = result.result;
              }
            },
            onComplete: () => {
              engine.shutdown();
              resolve(finalText);
            },
            onError: (sid: string, errorCode: number, errorMessage: string) => {
              engine.shutdown();
              reject(new Error(`asr error ${errorCode}: ${errorMessage}`));
            }
          });
          engine.startListening({
            sessionId,
            audioInfo: { audioType: 'pcm', sampleRate: 16000, soundChannel: 1, sampleBit: 16 }
          });
          this.pumpFileToEngine(file, engine, sessionId);
        }
      );
    });
  }

  private pumpFileToEngine(file: fileIo.File, engine: speechRecognizer.SpeechRecognitionEngine, sessionId: string): void {
    const CHUNK_SIZE = 3200; // 16kHz * 16bit * 单声道 ≈ 100ms
    const buffer = new ArrayBuffer(CHUNK_SIZE);
    let position = 0;
    const readNext = (): void => {
      let readLen = 0;
      try {
        readLen = fileIo.readSync(file.fd, buffer, { offset: position });
      } catch (_) {
        engine.finish(sessionId);
        return;
      }
      if (readLen <= 0) {
        engine.finish(sessionId);
        return;
      }
      position += readLen;
      engine.writeAudio(sessionId, new Uint8Array(buffer.slice(0, readLen)));
      readNext();
    };
    readNext();
  }
}

export const phoneWearSyncService = new PhoneWearSyncService();
