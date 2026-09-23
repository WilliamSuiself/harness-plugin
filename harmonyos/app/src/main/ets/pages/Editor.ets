import router from '@ohos.router'
import { Entry, entryFromInput, EntryKind } from '../model/Entry'
import { Vault, defaultVault } from '../model/Vault'
import { getVaultStore } from '../storage/VaultStore'

/**
 * Editor 屏：新建 / 编辑一条笔记。
 *
 * MVP 字段：
 *   - 类型（note/credential/profile/work；MVP 只渲染"笔记"/"凭证" 两个 chip，
 *     跟 Flutter 端这会话调整后的行为一致 —— 不让用户自选 8 种类型）
 *   - 类目 chip（一键追加到标签）+ 自由文本
 *   - 标题（一行）
 *   - 正文（多行）── 凭证时是单行 + 可点击眼睛切显隐
 *   - 到期日（可选 YYYY-MM-DD）
 *
 * ArkTS 约束：$$this.field 形参不能跨 Builder 通用，所以每个 TextField
 * 显式写一份 Column。这页代码看起来冗长，但 ArkTS 标准做法。
 */

interface RouteParams {
  id: string
}

@Entry
@Component
export struct Editor {
  private entryId: string = 'new'

  @State kind: EntryKind = 'note'
  @State label: string = ''
  @State value: string = ''
  @State tagsText: string = ''
  @State dueDate: string = ''
  @State hint: string = ''
  @State revealSecret: boolean = false
  @State saving: boolean = false
  @State categories: string[] = []

  aboutToAppear(): void {
    const params = router.getParams() as RouteParams | undefined
    this.entryId = params?.id ?? 'new'
    this.loadExisting()
    this.loadCategories()
  }

  private async loadExisting(): Promise<void> {
    if (this.entryId === 'new') return
    const vault = await getVaultStore().load()
    const found = vault.entries.find((e) => e.id === this.entryId)
    if (!found) return
    this.kind = found.kind
    this.label = found.label
    this.value = found.value
    this.tagsText = found.tags.join(', ')
    this.dueDate = found.dueDate ?? ''
    this.hint = found.hint ?? ''
  }

  private async loadCategories(): Promise<void> {
    const vault = await getVaultStore().load()
    this.categories = vault.categories
  }

  private parseTags(): string[] {
    return this.tagsText
      .split(/[,，]/)
      .map((t) => t.trim())
      .filter((t) => t.length > 0)
  }

  private async save(): Promise<void> {
    if (!this.label.trim()) return
    this.saving = true
    const vault = await getVaultStore().load()
    const tags = this.parseTags()
    const now = Date.now()

    if (this.entryId === 'new') {
      const newEntry = entryFromInput({
        id: 'entry_' + now.toString(36) + '_' + Math.floor(Math.random() * 1000).toString(36),
        kind: this.kind,
        label: this.label.trim(),
        value: this.value,
        tags: tags,
        dueDate: this.dueDate.trim() ? this.dueDate.trim() : undefined,
        hint: this.hint.trim() ? this.hint.trim() : undefined,
        createdAt: now,
        updatedAt: now
      })
      vault.entries.push(newEntry)
    } else {
      const idx = vault.entries.findIndex((e) => e.id === this.entryId)
      if (idx >= 0) {
        const old = vault.entries[idx]
        vault.entries[idx] = {
          id: old.id,
          kind: this.kind,
          label: this.label.trim(),
          value: this.value,
          tags: tags,
          dueDate: this.dueDate.trim() ? this.dueDate.trim() : undefined,
          hint: this.hint.trim() ? this.hint.trim() : undefined,
          createdAt: old.createdAt,
          updatedAt: now
        }
      }
    }

    // Auto-register tags as categories —— 与 Flutter VaultSession.upsertEntry 一致。
    for (const t of tags) {
      if (this.categories.indexOf(t) < 0) {
        this.categories.push(t)
      }
    }
    vault.categories = this.categories

    await getVaultStore().save(vault)
    this.saving = false
    router.back()
  }

  build() {
    Column() {
      // 顶部栏
      Row() {
        Button('返回')
          .onClick(() => router.back())
          .backgroundColor('#00000000')
          .fontColor('#333333')
          .height(36)

        Blank()

        Text(this.entryId === 'new' ? '新建条目' : '编辑条目')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)

        Blank()

        Button(this.saving ? '保存中…' : '保存')
          .onClick(() => this.save())
          .backgroundColor('#0D9FFB')
          .fontColor('#FFFFFF')
          .height(36)
          .enabled(this.label.trim().length > 0 && !this.saving)
      }
      .width('100%')
      .padding({ left: 8, right: 8, top: 12, bottom: 12 })

      Scroll() {
        Column() {
          // 类型
          Row() {
            Text('类型')
              .fontSize(13)
              .fontColor('#666666')
              .width(56)

            Row() {
              Text('笔记').fontSize(13)
                .fontColor(this.kind === 'note' ? '#FFFFFF' : '#333333')
            }
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .backgroundColor(this.kind === 'note' ? '#0D9FFB' : '#FFFFFF')
            .borderRadius(20)
            .margin({ right: 8 })
            .onClick(() => this.kind = 'note')

            Row() {
              Text('凭证').fontSize(13)
                .fontColor(this.kind === 'credential' ? '#FFFFFF' : '#333333')
            }
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .backgroundColor(this.kind === 'credential' ? '#0D9FFB' : '#FFFFFF')
            .borderRadius(20)
            .margin({ right: 8 })
            .onClick(() => this.kind = 'credential')
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12 })

          // 类目 chips + 标签输入
          if (this.categories.length > 0) {
            Row() {
              Text('类目')
                .fontSize(13)
                .fontColor('#666666')
                .width(56)
              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(this.categories, (c: string) => {
                  Row() {
                    Text(c).fontSize(13).fontColor('#333333')
                  }
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .backgroundColor('#F0F0F0')
                  .borderRadius(20)
                  .margin({ right: 8, bottom: 8 })
                  .onClick(() => {
                    const list = this.parseTags()
                    if (list.indexOf(c) < 0) {
                      list.push(c)
                      this.tagsText = list.join(', ')
                    }
                  })
                }, (c: string) => c)
              }
              .layoutWeight(1)
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 12 })
          }

          // 标签文本框
          Column() {
            Text('类目/标签（逗号分隔）')
              .fontSize(12)
              .fontColor('#999999')
            TextInput({ text: $$this.tagsText, placeholder: '例：工作, 家庭' })
              .width('100%')
              .height(40)
              .backgroundColor('#FFFFFF')
              .borderRadius(6)
              .padding({ left: 8, right: 8 })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12 })

          // 标题
          Column() {
            Text('标题')
              .fontSize(12)
              .fontColor('#999999')
            TextInput({ text: $$this.label, placeholder: '' })
              .width('100%')
              .height(40)
              .backgroundColor('#FFFFFF')
              .borderRadius(6)
              .padding({ left: 8, right: 8 })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12 })

          // 正文（凭证：单行 + 显隐；其他：多行）
          if (this.kind === 'credential') {
            Row() {
              TextInput({ text: $$this.value, placeholder: '凭证值（默认隐藏）' })
                .layoutWeight(1)
                .type(this.revealSecret ? InputType.Normal : InputType.Password)
              Button(this.revealSecret ? '🙈' : '👁')
                .backgroundColor('#00000000')
                .fontColor('#666666')
                .height(36)
                .width(48)
                .onClick(() => this.revealSecret = !this.revealSecret)
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 12 })

            Column() {
              Text('非秘密提示 hint（例：ends 8a1f）')
                .fontSize(12)
                .fontColor('#999999')
              TextInput({ text: $$this.hint, placeholder: '' })
                .width('100%')
                .height(40)
                .backgroundColor('#FFFFFF')
                .borderRadius(6)
                .padding({ left: 8, right: 8 })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 12 })
          } else {
            TextArea({ text: $$this.value, placeholder: '在这里写下正文…' })
              .width('100%')
              .height(180)
              .padding(12)
              .margin({ left: 16, right: 16, top: 12 })
              .backgroundColor('#FFFFFF')
              .borderRadius(8)
          }

          // 到期日（仅 note）
          if (this.kind === 'note') {
            Column() {
              Text('到期日（可选）')
                .fontSize(12)
                .fontColor('#999999')
              TextInput({ text: $$this.dueDate, placeholder: 'YYYY-MM-DD' })
                .width('100%')
                .height(40)
                .backgroundColor('#FFFFFF')
                .borderRadius(6)
                .padding({ left: 8, right: 8 })
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 12 })
          }
        }
      }
      .layoutWeight(1)
      .scrollable(ScrollDirection.Vertical)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F7F8FA')
  }
}
