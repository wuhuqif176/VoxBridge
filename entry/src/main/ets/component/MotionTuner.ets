import { Motion, SpringTuning } from './Motion';
import { StreamService } from '../services/StreamService';

// 动效调校面板：两个滑块调整动画强度 / 速度并即时重算 Motion 的 springMotion token；
// 曲线预览由同一组 response/damping 推导，圆点按真实 Motion.enter 曲线重播。
@Component
export struct MotionTuner {
  @StorageProp('cfgAnimIntensity') @Watch('onTuningChanged') intensity: number = 0.5;
  @StorageProp('cfgAnimSpeed') @Watch('onTuningChanged') speed: number = 1;
  @StorageProp('themeAccent') accentHex: string = '#007AFF';
  @State chartW: number = 0;
  @State trackMax: number = 0;
  @State dotX: number = 0;
  private svc: StreamService = StreamService.getInstance();
  private replayTimer: number = -1;
  private dotTimer: number = -1;

  aboutToDisappear(): void {
    if (this.replayTimer !== -1) {
      clearTimeout(this.replayTimer);
      this.replayTimer = -1;
    }
    if (this.dotTimer !== -1) {
      clearTimeout(this.dotTimer);
      this.dotTimer = -1;
    }
  }

  private accentColor(): string {
    return this.accentHex;
  }

  private onTuningChanged(): void {
    this.scheduleReplay();
  }

  private scheduleReplay(): void {
    if (this.replayTimer !== -1) {
      clearTimeout(this.replayTimer);
    }
    this.replayTimer = setTimeout((): void => {
      this.replayTimer = -1;
      this.replay();
    }, 100);
  }

  // 复位到起点（零时长瞬移）后用真实 Motion.enter 曲线跑一遍，拖动滑块即可对比曲线手感。
  private replay(): void {
    if (this.trackMax <= 0) {
      return;
    }
    this.getUIContext().animateTo({ duration: 0 }, (): void => {
      this.dotX = 0;
    });
    if (this.dotTimer !== -1) {
      clearTimeout(this.dotTimer);
    }
    this.dotTimer = setTimeout((): void => {
      this.dotTimer = -1;
      this.getUIContext().animateTo({ curve: Motion.enter }, (): void => {
        this.dotX = this.trackMax;
      });
    }, 30);
  }

  private springStep(response: number, damping: number, t: number): number {
    const wn = 2 * Math.PI / Math.max(0.05, response);
    if (damping >= 0.999) {
      const x = wn * t;
      return 1 - Math.exp(-x) * (1 + x);
    }
    const root = Math.sqrt(1 - damping * damping);
    const wd = wn * root;
    const env = Math.exp(-damping * wn * t);
    return 1 - env * (Math.cos(wd * t) + (damping / root) * Math.sin(wd * t));
  }

  // 绘制 [0, response*1.6] 的弹簧阶跃响应曲线（含过冲），纵轴上限 1.32 留出回弹空间。
  private curveCommands(): string {
    const w = this.chartW;
    if (w < 40) {
      return '';
    }
    // 直接读取 this.intensity / this.speed 建立属性依赖，拖动滑块时 Path.commands 才会重新求值重绘。
    const spec: SpringTuning = Motion.spec(0.42, 0.88, this.intensity, this.speed);
    const horizon = Math.max(0.25, spec.response * 1.6);
    const padX = 6;
    const plotH = 88;
    const plotW = w - padX * 2;
    const s = this.getUIContext().vp2px(1);
    const samples = 44;
    let cmd = '';
    for (let i = 0; i <= samples; i++) {
      const t = horizon * i / samples;
      const v = this.springStep(spec.response, spec.damping, t);
      const x = padX + plotW * i / samples;
      let y = 10 + plotH * (1 - v / 1.32);
      if (y < 2) {
        y = 2;
      } else if (y > 106) {
        y = 106;
      }
      cmd += `${i === 0 ? 'M' : 'L'}${(x * s).toFixed(1)},${(y * s).toFixed(1)} `;
    }
    return cmd;
  }

  private enterSpecText(): string {
    const spec: SpringTuning = Motion.spec(0.42, 0.88, this.intensity, this.speed);
    return `响应 ${spec.response.toFixed(2)}s · 阻尼 ${spec.damping.toFixed(2)}`;
  }

  private intensityLabel(): string {
    const pct = Math.round(this.intensity * 100);
    if (pct < 34) {
      return `${pct} · 克制`;
    }
    if (pct < 70) {
      return `${pct} · 标准`;
    }
    return `${pct} · 弹性`;
  }

  private speedLabel(): string {
    return `${this.speed.toFixed(2)}×`;
  }

  private isPreset(i: number, s: number): boolean {
    return Math.abs(this.intensity - i) < 0.06 && Math.abs(this.speed - s) < 0.06;
  }

  private applyPreset(i: number, s: number): void {
    this.svc.setAnimTuning(i, s);
  }

  @Builder
  PresetChip(label: string, i: number, s: number) {
    Text(label)
      .fontSize(12)
      .fontWeight(this.isPreset(i, s) ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.isPreset(i, s) ? Color.White : $r('app.color.text_secondary'))
      .height(30)
      .padding({ left: 14, right: 14 })
      .borderRadius(15)
      .backgroundColor(this.isPreset(i, s) ? this.accentColor() : $r('app.color.btn_unselected_bg'))
      .onClick(() => {
        this.applyPreset(i, s);
      })
  }

  @Builder
  SliderHead(title: string, valueText: string) {
    Row() {
      Text(title)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
      Blank()
      Text(valueText)
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
    }
    .width('100%')
    .height(30)
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Column({ space: 10 }) {
      Row() {
        Text('实时曲线预览')
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
        Blank()
        Text(this.enterSpecText())
          .fontSize(12)
          .fontColor($r('app.color.text_hint'))
      }
      .width('100%')

      Stack({ alignContent: Alignment.TopStart }) {
        // 网格：目标线（1.0）、零线（0）与顶部上限
        Column().width('100%').height(1).backgroundColor($r('app.color.divider')).position({ x: 0, y: 31 })
        Column().width('100%').height(1).backgroundColor($r('app.color.divider')).position({ x: 0, y: 98 })
        if (this.chartW >= 40) {
          Path()
            .commands(this.curveCommands())
            .fillOpacity(0)
            .stroke(this.accentColor())
            .strokeWidth(2.2)
            .strokeLineCap(LineCapStyle.Round)
            .width(this.chartW)
            .height(108)
            .position({ x: 0, y: 0 })
        }
        Text('1.0')
          .fontSize(9)
          .fontColor($r('app.color.text_hint'))
          .position({ x: 4, y: 20 })
        Text('0')
          .fontSize(9)
          .fontColor($r('app.color.text_hint'))
          .position({ x: 4, y: 86 })
      }
      .width('100%')
      .height(108)
      .borderRadius(12)
      .backgroundColor($r('app.color.log_bg'))
      .clip(true)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w = newArea.width;
        if (typeof w === 'number' && w > 40 && Math.abs(w - this.chartW) > 0.5) {
          this.chartW = w;
        }
      })

      // 实际曲线演示：圆点每次改动沿真实 Motion.enter 曲线从起点跑到终点。
      Stack({ alignContent: Alignment.Start }) {
        Column()
          .width('100%')
          .height(4)
          .borderRadius(2)
          .backgroundColor($r('app.color.clip_idle'))
          .position({ x: 0, y: 7 })
        Circle({ width: 18, height: 18 })
          .fill(this.accentColor())
          .shadow({ radius: 6, color: 'rgba(0,0,0,0.18)', offsetY: 2 })
          .position({ x: 0, y: 0 })
          .translate({ x: this.dotX })
      }
      .width('100%')
      .height(18)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const w = newArea.width;
        if (typeof w === 'number' && w > 18) {
          this.trackMax = w - 18;
        }
      })

      Row({ space: 8 }) {
        this.PresetChip('克制', 0.15, 0.8)
        this.PresetChip('标准', 0.5, 1.0)
        this.PresetChip('弹性', 0.9, 1.25)
      }
      .width('100%')
      .margin({ top: 2 })

      this.SliderHead('动画强度', this.intensityLabel())
      Slider({
        value: this.intensity * 100,
        min: 0,
        max: 100,
        step: 1,
        style: SliderStyle.OutSet
      })
        .width('100%')
        .selectedColor(this.accentColor())
        .trackColor($r('app.color.clip_idle'))
        .blockColor(Color.White)
        .onChange((value: number) => {
          this.svc.setAnimIntensity(value / 100);
        })

      this.SliderHead('动画速度', this.speedLabel())
      Slider({
        value: this.speed * 100,
        min: 50,
        max: 150,
        step: 5,
        style: SliderStyle.OutSet
      })
        .width('100%')
        .selectedColor(this.accentColor())
        .trackColor($r('app.color.clip_idle'))
        .blockColor(Color.White)
        .onChange((value: number) => {
          this.svc.setAnimSpeed(value / 100);
        })

      Text('强度越大回弹越明显，速度越大到达越快；影响全应用弹簧转场与折叠/开关动效。')
        .fontSize(11)
        .fontColor($r('app.color.text_hint'))
        .width('100%')
    }
    .width('100%')
  }
}
