import { curves } from '@kit.ArkUI';
import { Motion } from './Motion';

// 可视化模式切换条：固定胶囊分段控件，四等分 + 选中滑块弹簧平移（Motion.pop）。
// 供 VizPage 竖屏（图表上方）与横屏（右栏顶部）共用。
const MODE_LABELS: string[] = ['电平图', '波形', '电平表', '涟漪'];

@Component
export struct VizDock {
  @Prop selected: number = 0;
  onSelect: (index: number) => void = (index: number): void => {};
  @StorageProp('themeAccent') accentHex: string = '#007AFF';
  @StorageProp('animRevision') animRevision: number = 0;
  @State barW: number = 0;

  private accentColor(): string {
    return this.accentHex;
  }

  private curve(): curves.ICurve {
    // 读取 animRevision 建立依赖：动效调校后重建并换用新曲线
    return this.animRevision >= 0 ? Motion.pop : Motion.pop;
  }

  private thumbW(): number {
    return this.barW > 8 ? (this.barW - 8) / MODE_LABELS.length : 0;
  }

  build() {
    Stack({ alignContent: Alignment.Start }) {
      Row()
        .width(this.thumbW())
        .height(32)
        .borderRadius(16)
        .backgroundColor(this.accentColor())
        .translate({ x: 4 + this.selected * this.thumbW() })
        .animation({ curve: this.curve() })

      Row() {
        ForEach(MODE_LABELS, (label: string, index: number) => {
          Text(label)
            .fontSize(12.5)
            .fontWeight(this.selected === index ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.selected === index ? '#FFFFFF' : '#9A9AA6')
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .height(32)
            .onClick(() => {
              this.onSelect(index);
            })
        }, (label: string) => label)
      }
      .width('100%')
      .height(40)
      .padding({ left: 4, right: 4 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height(40)
    .borderRadius(20)
    .backgroundColor('rgba(255,255,255,0.07)')
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w = newArea.width;
      if (typeof w === 'number' && w > 40 && Math.abs(w - this.barW) > 0.5) {
        this.barW = w;
      }
    })
  }
}
