import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { watchNoteStore } from '../services/WatchNoteStore';

export default class WatchEntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, 'WatchMemoryPets', 'WatchEntryAbility onCreate');
    watchNoteStore.init(this.context);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/WatchMainPage', (err) => {
      if (err.code) {
        hilog.error(0x0000, 'WatchMemoryPets', 'loadContent failed: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(0x0000, 'WatchMemoryPets', 'loadContent succeeded');
    });
  }
}
