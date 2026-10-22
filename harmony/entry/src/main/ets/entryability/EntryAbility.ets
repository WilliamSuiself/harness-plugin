import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { appBootstrap } from '../services/AppBootstrap';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, 'MemoryPets', 'EntryAbility onCreate');
    // 小艺端插件以 UI_ABILITY_BACKGROUND 模式唤起时不会加载 MainPage，
    // 这里是意图执行器能拿到可用 vaultStore 的唯一初始化入口。
    appBootstrap.ensureInit(this.context);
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
