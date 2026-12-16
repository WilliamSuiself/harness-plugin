import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { appBootstrap } from '../services/AppBootstrap';
import { phoneWearSyncService } from '../services/PhoneWearSyncService';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, 'MemoryPets', 'EntryAbility onCreate');
    // 小艺端插件以 UI_ABILITY_BACKGROUND 模式唤起时不会加载 MainPage，
    // 这里是意图执行器能拿到可用 vaultStore 的唯一初始化入口。
    appBootstrap.ensureInit(this.context);
    // 注册手表侧 WearEngine 文件接收——Wear Engine 服务审批通过前这里会
    // 静默失败（见 PhoneWearSyncService 内的说明），不影响其余功能。
    phoneWearSyncService.start(this.context).catch((err: Error) => {
      hilog.warn(0x0000, 'MemoryPets', 'phoneWearSyncService.start failed: %{public}s', err.message);
    });
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/MainPage', (err) => {
      if (err.code) {
        hilog.error(0x0000, 'MemoryPets', 'loadContent failed: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(0x0000, 'MemoryPets', 'loadContent succeeded');
    });
  }
}
