import { insightIntent, InsightIntentEntry, InsightIntentEntryExecutor } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { appBootstrap } from '../services/AppBootstrap';
import { vaultStore } from '../services/VaultStore';
import { createEntry, EntryKind } from '../model/EntryModel';

const LOG_TAG = 0xA002;

class SaveNoteResultDef {
  public msg: string = '';
}

/**
 * 端插件意图 SaveNote —— 对应小艺"随手记"智能体里的 SaveNote 工具。
 *
 * 职责边界：云端智能体负责自然语言理解（判断"这句话该记下来"）和参数
 * 抽取（title/content），端侧只做一件事——落库。不调用任何云端模型，
 * 不产生 token 费用。executeMode 用 UI_ABILITY_BACKGROUND，意图执行时
 * 通过 Call 唤起 EntryAbility，不会弹出界面、不打断用户当前操作。
 */
@InsightIntentEntry({
  intentName: 'SaveNote',
  domain: 'NoteDomain',
  intentVersion: '1.0.0',
  displayName: '记笔记',
  displayDescription: '把一句话 / 一件事记录到随手记小秘书',
  llmDescription: '当用户在陈述一件事、一个想法、一段经历、一个待办、一句感想时调用，把内容保存为一条笔记。即使用户没有说"记一下""记录"这类字眼，只要内容值得记录就应该调用；只有在用户明显只是打招呼、寒暄、提问时才不调用。',
  keywords: ['记一下', '记住', '记录', '写笔记', 'SaveNote'],
  abilityName: 'EntryAbility',
  executeMode: [insightIntent.ExecuteMode.UI_ABILITY_BACKGROUND],
  parameters: {
    '$schema': 'http://json-schema.org/draft-07/schema#',
    'type': 'object',
    'title': 'SaveNote Schema',
    'description': '保存一条笔记需要的字段',
    'properties': {
      'title': {
        'type': 'string',
        'description': '笔记标题，可留空；留空时用内容的前 18 个字当标题'
      },
      'content': {
        'type': 'string',
        'description': '要记录的完整内容',
        'minLength': 1
      }
    },
    'required': ['content']
  }
})
export default class SaveNoteImpl extends InsightIntentEntryExecutor<SaveNoteResultDef> {
  public title?: string = '';
  public content: string = '';

  async onExecute(): Promise<insightIntent.IntentResult<SaveNoteResultDef>> {
    try {
      await appBootstrap.whenReady();
      const content = (this.content ?? '').trim();
      if (content.length === 0) {
        return { code: 1, result: { msg: '内容为空，未记录' } };
      }
      const title = (this.title ?? '').trim();
      const entry = createEntry(
        title.length > 0 ? title : content.substring(0, 18),
        content,
        EntryKind.NOTE
      );
      await vaultStore.upsert(entry);
      hilog.info(LOG_TAG, 'MemoryPets', 'SaveNote executed, entryId=%{public}s', entry.id);
      return { code: 0, result: { msg: '已记录' } };
    } catch (e) {
      hilog.error(LOG_TAG, 'MemoryPets', 'SaveNote failed: %{public}s', JSON.stringify(e));
      return { code: 1, result: { msg: '记录失败' } };
    }
  }
}
