// 专业术语提示按钮：点击显示简述气泡（bindPopup）。
@Component
export struct HelpDot {
  @Prop text: string = '';
  @State show: boolean = false;

  build() {
    Text('?')
      .fontSize(10)
      .fontWeight(FontWeight.Bold)
      .fontColor($r('app.color.text_secondary'))
      .textAlign(TextAlign.Center)
      .width(16)
      .height(16)
      .borderRadius(8)
      .backgroundColor($r('app.color.btn_unselected_bg'))
      .onClick(() => {
        this.show = !this.show;
      })
      .bindPopup(this.show, {
        message: this.text,
        placement: Placement.Bottom,
        popupColor: $r('app.color.card_bg'),
        enableArrow: true,
        autoCancel: true,
        onStateChange: (event: PopupStateChangeParam) => {
          this.show = event.isVisible;
        }
      })
  }
}
