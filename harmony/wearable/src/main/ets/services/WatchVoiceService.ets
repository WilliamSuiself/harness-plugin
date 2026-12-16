import { audio } from '@kit.AudioKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'WatchVoice';

/**
 * 手表上的语音识别能力（SystemCapability.AI.SpeechRecognizer）不在
 * Wearable 最小保证能力集里，官方 Codelab 也明确只支持手机/平板/2in1——
 * 所以手表这边不做本地转文字，只负责录"干净的" 16kHz/单声道/16bit PCM，
 * 原始字节直接存成 .pcm 文件，发给手机后由手机侧 CoreSpeechKit 转写。
 */
export const PCM_SAMPLE_RATE = 16000;
export const PCM_CHANNELS = 1;
export const PCM_SAMPLE_BIT = 16;

export interface RecordResult {
  filePath: string;
}

export class WatchVoiceService {
  private capturer?: audio.AudioCapturer;
  private chunks: Uint8Array[] = [];
  private recording = false;

  isRecording(): boolean {
    return this.recording;
  }

  async start(): Promise<void> {
    if (this.recording) {
      return;
    }
    this.chunks = [];
    const streamInfo: audio.AudioStreamInfo = {
      samplingRate: audio.AudioSamplingRate.SAMPLE_RATE_16000,
      channels: audio.AudioChannel.CHANNEL_1,
      sampleFormat: audio.AudioSampleFormat.SAMPLE_FORMAT_S16LE,
      encodingType: audio.AudioEncodingType.ENCODING_TYPE_RAW
    };
    const capturerInfo: audio.AudioCapturerInfo = {
      source: audio.SourceType.SOURCE_TYPE_MIC,
      capturerFlags: 0
    };
    this.capturer = await audio.createAudioCapturer({ streamInfo, capturerInfo });
    this.capturer.on('readData', (buffer: ArrayBuffer) => {
      this.chunks.push(new Uint8Array(buffer));
    });
    await this.capturer.start();
    this.recording = true;
    hilog.info(0x0000, TAG, 'recording started');
  }

  /** @param filesDirPath 调用方传入 context.filesDir，录音文件落在 App 私有目录下 */
  async stop(filesDirPath: string): Promise<RecordResult | undefined> {
    if (!this.recording || !this.capturer) {
      return undefined;
    }
    const capturer = this.capturer;
    this.recording = false;
    this.capturer = undefined;
    try {
      await capturer.stop();
      await capturer.release();
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(0x0000, TAG, 'stop capturer failed: %{public}s', e.message);
    }

    const totalLength = this.chunks.reduce((sum, chunk) => sum + chunk.length, 0);
    const chunks = this.chunks;
    this.chunks = [];
    if (totalLength === 0) {
      return undefined;
    }
    const merged = new Uint8Array(totalLength);
    let offset = 0;
    chunks.forEach((chunk) => {
      merged.set(chunk, offset);
      offset += chunk.length;
    });

    const filePath = `${filesDirPath}/watch_note_${Date.now()}.pcm`;
    try {
      const file = fileIo.openSync(filePath, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
      fileIo.writeSync(file.fd, merged.buffer);
      fileIo.closeSync(file);
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(0x0000, TAG, 'write pcm file failed: %{public}s', e.message);
      return undefined;
    }
    return { filePath };
  }
}

export const watchVoiceService = new WatchVoiceService();
