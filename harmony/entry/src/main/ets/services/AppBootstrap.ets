import { common } from '@kit.AbilityKit';
import { vaultStore } from './VaultStore';

/**
 * vaultStore 需要一次 preferences 初始化才能读写，而现在有两条路径都可能
 * 是进程里第一个跑到的入口：
 *   1. 用户正常点开 App —— MainPage.aboutToAppear() 触发。
 *   2. 小艺智能体通过端插件（InsightIntent）以后台 Call 模式唤起 App ——
 *      这种情况下 MainPage 不会加载，EntryAbility.onCreate() 是进程里
 *      唯一会跑到的生命周期钩子，必须在这里就开始初始化。
 *
 * 用一个被 memo 住的 Promise 把两条路径收敛到同一次 vaultStore.init()
 * 调用：谁先到就由谁触发真正的初始化，另一条路径只是 await 同一个
 * Promise——避免重复 init() 把内存态重新用磁盘态覆盖一遍。
 */
class AppBootstrap {
  private readyPromise?: Promise<void>;

  /** 持有 context 的调用方（EntryAbility.onCreate / MainPage）用这个。 */
  ensureInit(context: common.Context): Promise<void> {
    if (!this.readyPromise) {
      this.readyPromise = vaultStore.init(context);
    }
    return this.readyPromise;
  }

  /**
   * 没有 context 的调用方（意图执行器，`InsightIntentContext` 不提供
   * `common.Context`）用这个——假定 EntryAbility.onCreate 已经先调用过
   * ensureInit（后台 Call 唤起必然先构造出 Ability 实例才能投递意图）。
   * 理论上不会出现还没 ensureInit 过的情况，但保底返回一个立即 resolve
   * 的 Promise，避免意图执行器里 await 到一个 undefined 卡死。
   */
  whenReady(): Promise<void> {
    return this.readyPromise ?? Promise.resolve();
  }
}

export const appBootstrap = new AppBootstrap();
