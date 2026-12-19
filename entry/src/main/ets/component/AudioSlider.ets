// 输入增益滑块，改用系统 Slider（与动效面板、EQ 频段一致的原生胶囊轨道 + 圆形滑块），
// 统一全项目滑块视觉；-24~+24 dB，0.5dB 步进，值由宿主经 @Prop 回流。
// 横向拖拽由系统 Slider 内部手势接管，导航条已禁用横滑切页。
@Component
export struct AudioSlider {
  @Prop value: number = 0;
  onValue: (v: number) => void = (v: number): void => {};
  dark: boolean = false;
  @StorageProp('themeAccent') accentHex: string = '#007AFF';
  @StorageProp('themeAccentRgb') accentRgb: string = '0,122,255';

  private accentColor(): string {
    return this.accentHex;
  }

  private scaleColor(): ResourceColor {
    return this.dark ? '#59FFFFFF' : $r('app.color.text_hint');
  }

  build() {
    Column({ space: 6 }) {
      Slider({
        value: this.value,
        min: -24,
        max: 24,
        step: 0.5,
        style: SliderStyle.OutSet
      })
        .width('100%')
        .selectedColor(this.accentColor())
        .trackColor(this.dark ? '#2EFFFFFF' : $r('app.color.clip_idle'))
        .blockColor(Color.White)
        .blockBorderColor(this.dark ? '#33FFFFFF' : $r('app.color.clip_idle'))
        .blockBorderWidth(1)
        .onChange((value: number) => {
          const v = Math.round(value * 2) / 2;
          if (v !== this.value) {
            this.onValue(v);
          }
        })

      Stack({ alignContent: Alignment.Start }) {
        Text('-24')
          .fontSize(7.5)
          .fontColor(this.scaleColor())
          .position({ x: 0, y: 0 })
        Text('-12')
          .fontSize(7.5)
          .fontColor(this.scaleColor())
          .position({ x: '25%', y: 0 })
          .markAnchor({ x: '50%' })
        Text('0')
          .fontSize(7.5)
          .fontColor(this.scaleColor())
          .position({ x: '50%', y: 0 })
          .markAnchor({ x: '50%' })
        Text('+12')
          .fontSize(7.5)
          .fontColor(this.scaleColor())
          .position({ x: '75%', y: 0 })
          .markAnchor({ x: '50%' })
        Text('+24')
          .fontSize(7.5)
          .fontColor(this.scaleColor())
          .position({ x: '100%', y: 0 })
          .markAnchor({ x: '100%' })
      }
      .width('100%')
      .height(10)
    }
    .width('100%')
  }
}
