import { curves } from '@kit.ArkUI';
import { Motion } from './Motion';

// 设置页可折叠分组卡：内容常驻并由 Scroll 解除高度约束实测高度 contentH，
// 展开/收起通过 animateTo(Motion.fold) 将 foldH 在 0 与 contentH 间弹性过渡，外层随高度撑开/回卷并裁剪。
@Component
export struct SettingGroup {
  @Prop title: string = '';
  @Prop summary: string = '';
  @Prop @Watch('onExpandedChanged') expanded: boolean = false;
  // 动效参数变更的修订号，变化时本组件重建，动画读取最新 Motion.fold 曲线。
  @Prop animRev: number = 0;
  onToggle: () => void = (): void => {};
  @State contentH: number = 0;
  @State foldH: number = 0;

  @Builder
  emptyContent(): void {
  }

  @BuilderParam content: () => void = this.emptyContent;

  private foldCurve(): curves.ICurve {
    // 读取 animRev 建立依赖：动效调校滑块变化后重建并换用新曲线
    return this.animRev >= 0 ? Motion.fold : Motion.fold;
  }

  private onExpandedChanged(): void {
    const target = this.expanded ? this.contentH : 0;
    this.getUIContext().animateTo({ curve: this.foldCurve() }, (): void => {
      this.foldH = target;
    });
  }

  private onContentMeasured(h: number): void {
    if (h <= 0 || Math.abs(h - this.contentH) <= 0.5) {
      return;
    }
    this.contentH = h;
    if (this.expanded) {
      // 展开态下内容高度变化（首次布局或内部 EQ 展开）时同步外层高度，不叠加额外动画避免抖动。
      this.foldH = h;
    }
  }

  build() {
    Column() {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(this.title)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
          Text(this.summary)
            .fontSize(12)
            .fontColor($r('app.color.text_hint'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Text('›')
          .fontSize(18)
          .fontColor($r('app.color.text_hint'))
          .width(40)
          .height(40)
          .textAlign(TextAlign.Center)
          .rotate({ angle: this.expanded ? 90 : 0 })
          .animation({ curve: this.foldCurve() })
      }
      .width('100%')
      .height(48)
      .onClick(() => {
        this.onToggle();
      })

      // 复用 EQ 折叠区的成熟测量法，Scroll 对子组件施加无限高度约束，内容恒按自然高度测量；
      // 外层高度 foldH 由 animateTo(Motion.fold) 显式驱动并 clip，实现真正的折叠/展开。
      Scroll() {
        Column() {
          this.content()
        }
        .width('100%')
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const h = newArea.height;
          if (typeof h === 'number') {
            this.onContentMeasured(h);
          }
        })
      }
      .width('100%')
      .height(this.foldH)
      .align(Alignment.Top)
      .clip(true)
      .backgroundColor($r('app.color.card_bg'))
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.None)
      .nestedScroll({
        scrollForward: NestedScrollMode.PARENT_FIRST,
        scrollBackward: NestedScrollMode.PARENT_FIRST
      })
    }
    .width('100%')
    .padding(12)
    .borderRadius(15)
    .backgroundColor($r('app.color.card_bg'))
    .border({ width: 1, color: $r('app.color.mat_line') })
  }
}
