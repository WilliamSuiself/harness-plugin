import { insightIntent, InsightIntentEntry, InsightIntentEntryExecutor } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { appBootstrap } from '../services/AppBootstrap';
import { reminderService } from '../services/ReminderService';

const LOG_TAG = 0xA003;

class SetReminderResultDef {
  public msg: string = '';
}

/**
 * 端插件意图 SetReminder —— 对应小艺"随手记"智能体里的 SetReminder 工具。
 *
 * `when` 要求云端已经把"十分钟后"/"明天九点"这类自然语言解析成绝对时间
 * （ISO 8601，如 2026-10-05T09:00:00）。时间解析交给云端大模型而不是在
 * 端侧二次猜测，一是避免重复造轮子，二是避免端云两边对"现在是几点"的
 * 理解不一致产生偏差。
 *
 * 已知限制：提醒到点后的回调目前只在 MainPage 打开时注册（用于往聊天
 * 记录里插入一条系统消息），如果这条提醒是在 App 完全没打开过、仅靠
 * 后台 Call 唤起执行 onExecute 的情况下设置的，到点时不会有系统通知
 * 弹出——这里只保证"提醒被记下了"，不保证"到点后台也能推送通知"。
 * 真正做到锁屏/后台强提醒需要接入 NotificationKit 的后台代理提醒，
 * 不在本次改动范围内。
 */
@InsightIntentEntry({
  intentName: 'SetReminder',
  domain: 'NoteDomain',
  intentVersion: '1.0.0',
  displayName: '设置提醒',
  displayDescription: '在指定时间提醒用户',
  llmDescription: '当用户明确要求设置提醒，并且能确定具体时间时调用——时间必须换算成 ISO 8601 绝对时间再传入。如果用户没说清楚具体时间，不要猜测调用，应先追问"大概什么时候提醒你？"。',
  keywords: ['提醒我', '设置提醒', '到点叫我', 'SetReminder'],
  abilityName: 'EntryAbility',
  executeMode: [insightIntent.ExecuteMode.UI_ABILITY_BACKGROUND],
  parameters: {
    '$schema': 'http://json-schema.org/draft-07/schema#',
    'type': 'object',
    'title': 'SetReminder Schema',
    'description': '设置一条提醒需要的字段',
    'properties': {
      'when': {
        'type': 'string',
        'description': 'ISO 8601 绝对时间，例如 2026-10-05T09:00:00',
        'minLength': 1
      },
      'content': {
        'type': 'string',
        'description': '提醒的事项内容',
        'minLength': 1
      }
    },
    'required': ['when', 'content']
  }
})
export default class SetReminderImpl extends InsightIntentEntryExecutor<SetReminderResultDef> {
  public when: string = '';
  public content: string = '';

  async onExecute(): Promise<insightIntent.IntentResult<SetReminderResultDef>> {
    try {
      await appBootstrap.whenReady();
      const content = (this.content ?? '').trim();
      const whenMs = Date.parse(this.when ?? '');
      if (content.length === 0 || Number.isNaN(whenMs)) {
        return { code: 1, result: { msg: '时间或内容格式不对，未设置提醒' } };
      }
      if (whenMs <= Date.now()) {
        return { code: 1, result: { msg: '这个时间已经过去了，未设置提醒' } };
      }
      reminderService.schedule(content, whenMs);
      hilog.info(LOG_TAG, 'MemoryPets', 'SetReminder executed: %{public}s', content);
      return { code: 0, result: { msg: '提醒设置好了' } };
    } catch (e) {
      hilog.error(LOG_TAG, 'MemoryPets', 'SetReminder failed: %{public}s', JSON.stringify(e));
      return { code: 1, result: { msg: '设置提醒失败' } };
    }
  }
}
