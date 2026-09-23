import router from '@ohos.router'
import common from '@kit.AbilityKit'
import { getAgentConfigStore } from '../storage/AgentConfig'

/**
 * Settings 屏：鸿蒙智能体配置（baseUrl + apiKey）+ 测试连接 + 关于。
 *
 * MVP 字段：
 *   - Agent base URL
 *   - Agent API key （obscureText，提交后回显字符数）
 *   - 测试连接 → 走到一个空路径调用，按返回码给个状态文案
 *   - deviceId（只读）
 *   - 关于：版本号 + 跳转到 README（后续补）
 *
 * 这里暂不做云端同步设置（cloud account / serverUrl）—— 我们的同步走鸿蒙
 * 智能体的接口，与现有 packages/cloud-sync 是平行方案；待鸿蒙智能体那边
 * 协议稳定后再加。
 */

@Entry
@Component
export struct Settings {
  @State baseUrl: string = ''
  @State apiKey: string = ''
  @State deviceId: string = ''
  @State msg: string = ''
  @State testing: boolean = false
  @State hasKey: boolean = false

  aboutToAppear(): void {
    this.refresh()
  }

  private async refresh(): Promise<void> {
    const ctx = getContext() as common.UIAbilityContext
    const store = getAgentConfigStore()
    await store.init(ctx)
    const cfg = await store.load()
    this.baseUrl = cfg.baseUrl
    this.apiKey = ''
    this.deviceId = cfg.deviceId
    this.hasKey = cfg.apiKey.length > 0
  }

  private async onTest(): Promise<void> {
    this.testing = true
    this.msg = '测试连接中…'
    // MVP：仅做 baseUrl 是不是 http(s) 开头的本地检查；真正的 ping 留给下一版
    if (!this.baseUrl.startsWith('http')) {
      this.msg = '❌ baseUrl 必须以 http/https 开头'
    } else {
      this.msg = '✅ baseUrl 格式 OK（真实连通需要服务端运行）'
    }
    this.testing = false
  }

  private async onSaveKey(): Promise<void> {
    if (!this.apiKey.trim()) {
      this.msg = '❌ key 不能为空'
      return
    }
    const store = getAgentConfigStore()
    await store.setApiKey(this.apiKey.trim())
    this.apiKey = ''
    this.hasKey = true
    this.msg = '✅ API key 已保存'
  }

  private async onClearKey(): Promise<void> {
    const store = getAgentConfigStore()
    await store.setApiKey('')
    this.hasKey = false
    this.msg = '✅ API key 已清空'
  }

  private async onSaveBaseUrl(): Promise<void> {
    const store = getAgentConfigStore()
    await store.setBaseUrl(this.baseUrl.trim())
    this.msg = '✅ baseUrl 已保存'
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

        Text('设置')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)

        Blank()

        // 占位，让"保存"对齐
        Text(' ')
          .height(36)
          .width(48)
      }
      .width('100%')
      .padding({ left: 8, right: 8, top: 12, bottom: 12 })

      Scroll() {
        Column() {
          this.SectionTitle('鸿蒙智能体')
          this.HelpText('自然语言能直接操作笔记本（"记住 XXX"、"我有哪些工作笔记" 等）。'
            + 'baseUrl 与 API key 你在云端部署好鸿蒙智能体后填进来。')

          // baseUrl
          Column() {
            Text('Base URL')
              .fontSize(12)
              .fontColor('#999999')
            TextInput({ text: $$this.baseUrl, placeholder: 'https://api.example.com' })
              .width('100%')
              .height(40)
              .backgroundColor('#FFFFFF')
              .borderRadius(6)
              .padding({ left: 8, right: 8 })
              .onSubmit(() => this.onSaveBaseUrl())
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12 })

          // api key
          Column() {
            Text('API key')
              .fontSize(12)
              .fontColor('#999999')
            TextInput({ text: $$this.apiKey, placeholder: this.hasKey ? '已配置，输入新值覆盖' : '请填' })
              .width('100%')
              .height(40)
              .type(InputType.Password)
              .backgroundColor('#FFFFFF')
              .borderRadius(6)
              .padding({ left: 8, right: 8 })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12 })

          Row() {
            Button('保存 key')
              .onClick(() => this.onSaveKey())
              .backgroundColor('#0D9FFB')
              .fontColor('#FFFFFF')
              .height(36)
              .margin({ right: 8 })

            Button('清空 key')
              .onClick(() => this.onClearKey())
              .backgroundColor('#F0F0F0')
              .fontColor('#333333')
              .height(36)
              .enabled(this.hasKey)
          }
          .padding({ left: 16, right: 16, top: 12 })

          Button('测试连接')
            .onClick(() => this.onTest())
            .backgroundColor('#F0F0F0')
            .fontColor('#333333')
            .height(36)
            .margin({ left: 16, right: 16, top: 12 })
            .enabled(!this.testing)

          if (this.msg.length > 0) {
            Text(this.msg)
              .fontSize(13)
              .fontColor('#666666')
              .padding({ left: 16, right: 16, top: 12 })
          }

          this.SectionTitle('设备 ID')
          Text(this.deviceId)
            .fontSize(13)
            .fontColor('#333333')
            .padding({ left: 16, right: 16, top: 8 })

          this.SectionTitle('关于')
          Text('记忆宠物鸿蒙端 — MVP 1.0.0')
            .fontSize(13)
            .fontColor('#333333')
            .padding({ left: 16, right: 16, top: 8 })
          this.HelpText('数据全部存在本地 Preferences，云同步走鸿蒙智能体的 POST /v1/memorypets/agent。\n'
            + '完整说明见仓库根的 harmonyos/README.md。')
        }
      }
      .layoutWeight(1)
      .scrollable(ScrollDirection.Vertical)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F7F8FA')
  }

  @Builder
  SectionTitle(title: string) {
    Text(title)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor('#666666')
      .padding({ left: 16, right: 16, top: 24 })
  }

  @Builder
  HelpText(t: string) {
    Text(t)
      .fontSize(12)
      .fontColor('#999999')
      .padding({ left: 16, right: 16, top: 8 })
  }
}
