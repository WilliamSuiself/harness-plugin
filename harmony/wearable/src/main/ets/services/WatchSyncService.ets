import { wearEngine } from '@kit.WearEngine';
import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG = 'WatchSync';

/**
 * 手表和手机是同一个 App（同一个 bundleName），用同一套签名证书打包，
 * 所以双端用的 AppInfo.fingerprint 是同一个值——证书 SHA256 指纹（去掉冒号）。
 * 这里先写死当前 debug 签名证书的指纹；换发布证书签名后需要同步更新。
 */
export const PEER_BUNDLE_NAME = 'com.memorypets.suiyunhai';
export const PEER_APP_FINGERPRINT = 'DF21A3C09F7954579305F85C64F80CAD86F79853EE3A887C1DEC95D218DF3A37';

export class WatchSyncService {
  private async findPhone(context: common.Context): Promise<wearEngine.Device | undefined> {
    if (!canIUse('SystemCapability.Health.WearEngine')) {
      return undefined;
    }
    const deviceClient = wearEngine.getDeviceClient(context);
    const devices = await deviceClient.getConnectedDevices();
    return devices.find((d) => d.category === wearEngine.DeviceCategory.DEFAULT) ?? devices[0];
  }

  /** 把本地 pcm 文件发给手机；成功返回 true，手表侧只管发出去，具体转写由手机负责。 */
  async sendAudioFile(context: common.Context, filePath: string): Promise<boolean> {
    let file: fileIo.File | undefined;
    try {
      const device = await this.findPhone(context);
      if (!device) {
        hilog.warn(0x0000, TAG, 'no connected phone found');
        return false;
      }
      const p2pClient = wearEngine.getP2pClient(context);
      const appParam: wearEngine.P2pAppParam = {
        remoteApp: { bundleName: PEER_BUNDLE_NAME, fingerprint: PEER_APP_FINGERPRINT }
      };
      file = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
      const openedFile = file;
      const result = await new Promise<wearEngine.P2pResult>((resolve, reject) => {
        p2pClient.transferFile(device.randomId, appParam, { file: openedFile },
          (error: BusinessError, p2pResult: wearEngine.P2pResult) => {
            if (error) {
              reject(error);
              return;
            }
            if (p2pResult.code !== undefined) {
              resolve(p2pResult);
            }
          });
      });
      return result.code === wearEngine.P2pResultCode.COMMUNICATION_SUCCESS;
    } catch (err) {
      const e = err as BusinessError;
      hilog.error(0x0000, TAG, 'sendAudioFile failed: %{public}s', JSON.stringify(e));
      return false;
    } finally {
      if (file) {
        try {
          fileIo.closeSync(file);
        } catch (_) {
        }
      }
    }
  }
}

export const watchSyncService = new WatchSyncService();
