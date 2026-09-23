import router from '@ohos.router'
import { Entry } from '../model/Entry'
import { Vault, defaultVault } from '../model/Vault'
import { getVaultStore } from '../storage/VaultStore'

/**
 * Home 屏：笔记列表入口。
 *
 * MVP 第一版只做：
 *   - 顶部分类 chip 行（全部 + 持久化的类目）
 *   - 列表：每条卡片显示类型 chip + 标题 + 正文前 3 行
 *   - 顶部 ⚙ 按钮（设置），右下角悬浮 ➕（新建 → Editor）
 *
 * 宠物动画 / 标题栏缩略图 / 搜索框 在 Editor / Settings 稳定后下一版接入。
 */

interface CategoryChip {
  name: string
  count: number
}

@Entry
@Component
export struct Home {
  @State vault: Vault = defaultVault()
  @State selectedCategory: string | null = null

  aboutToAppear(): void {
    this.refresh()
  }

  private async refresh(): Promise<void> {
    this.vault = await getVaultStore().load()
  }

  private buildCategoryChips(): CategoryChip[] {
    const total = this.vault.entries.length
    const chips: CategoryChip[] = [{ name: '全部', count: total }]
    for (const c of this.vault.categories) {
      const n = this.vault.entries.filter((e) => e.tags.indexOf(c) >= 0).length
      chips.push({ name: c, count: n })
    }
    return chips
  }

  private filteredEntries(): Entry[] {
    if (this.selectedCategory === null || this.selectedCategory === '全部') {
      return this.vault.entries
    }
    const cat = this.selectedCategory
    return this.vault.entries.filter((e) => e.tags.indexOf(cat) >= 0)
  }

  build() {
    Stack() {
      Column() {
        // 顶部栏
        Row() {
          Row() {
            Text('宠物笔记')
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
            Text(' 🐾')
              .fontSize(18)
          }

          Blank()

          Button('⚙')
            .onClick(() => router.pushUrl({ url: 'pages/Settings' }))
            .backgroundColor('#00000000')
            .fontColor('#333333')
            .height(36)
            .width(36)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 12, bottom: 12 })

        // 分类 chip 行（无 Scroll：MVP 默认 4 类 + "全部" = 5 个，单行足够）
        Row() {
          ForEach(this.buildCategoryChips(), (chip: CategoryChip) => {
            this.CategoryChipView(chip, this.selectedCategory === chip.name, () => {
              this.selectedCategory = chip.name === '全部' ? null : chip.name
            })
          }, (chip: CategoryChip) => chip.name)
        }
        .padding({ left: 16, right: 16, bottom: 8 })
        .width('100%')

        // 列表
        if (this.filteredEntries().length === 0) {
          Column() {
            Text('还没有笔记')
              .fontSize(18)
              .fontColor('#999999')
            Text('点右下角 ➕ 新建一条吧')
              .fontSize(13)
              .fontColor('#AAAAAA')
              .margin({ top: 8 })
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
          .alignItems(HorizontalAlign.Center)
        } else {
          List({ space: 8 }) {
            ForEach(this.filteredEntries(), (entry: Entry) => {
              ListItem() {
                this.EntryCard(entry, () => {
                  router.pushUrl({ url: 'pages/Editor', params: { id: entry.id } })
                })
              }
            }, (entry: Entry) => entry.id)
          }
          .layoutWeight(1)
          .padding({ left: 16, right: 16 })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#F7F8FA')

      // FAB ➕
      Button('+')
        .fontSize(28)
        .width(56)
        .height(56)
        .borderRadius(28)
        .backgroundColor('#0D9FFB')
        .fontColor('#FFFFFF')
        .position({ x: '100%', y: '100%' })
        .offset({ x: -72, y: -72 })
        .onClick(() => router.pushUrl({ url: 'pages/Editor', params: { id: 'new' } }))
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  CategoryChipView(chip: CategoryChip, selected: boolean, onTap: () => void) {
    Row() {
      Text(chip.name + '（' + chip.count + '）')
        .fontSize(13)
        .fontColor(selected ? '#FFFFFF' : '#333333')
    }
    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
    .backgroundColor(selected ? '#0D9FFB' : '#FFFFFF')
    .borderRadius(20)
    .margin({ right: 8 })
    .onClick(() => onTap())
  }

  @Builder
  EntryCard(entry: Entry, onTap: () => void) {
    Column() {
      Row() {
        Text(entry.kind === 'credential' ? '凭证' : '笔记')
          .fontSize(11)
          .fontColor('#0D9FFB')
          .padding({ left: 8, right: 8, top: 2, bottom: 2 })
          .backgroundColor('#E8F4FE')
          .borderRadius(4)
        Blank()
        Text(formatTime(entry.updatedAt))
          .fontSize(11)
          .fontColor('#999999')
      }
      .width('100%')

      Text(entry.label)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .margin({ top: 6 })

      Text(entry.value)
        .fontSize(13)
        .fontColor('#666666')
        .maxLines(3)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: 4 })
    }
    .padding(12)
    .backgroundColor('#FFFFFF')
    .borderRadius(8)
    .width('100%')
    .onClick(() => onTap())
  }
}

function formatTime(ms: number): string {
  if (!ms) return ''
  const d = new Date(ms)
  const pad = (n: number) => (n < 10 ? '0' + n : '' + n)
  return d.getFullYear() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate())
}
