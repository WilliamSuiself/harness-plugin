import router from '@ohos.router'

@Entry
@Component
struct Index {
  build() {
    Column() {
      Text('记忆宠物')
        .fontSize(36)
        .fontWeight(FontWeight.Bold)
        .margin({ bottom: 12 })

      Text('鸿蒙版智能笔记本')
        .fontSize(16)
        .fontColor('#666666')
        .margin({ bottom: 32 })

      Button('进入笔记本')
        .onClick(() => {
          router.pushUrl({ url: 'pages/Home' })
        })
        .width('60%')
        .height(48)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
}
