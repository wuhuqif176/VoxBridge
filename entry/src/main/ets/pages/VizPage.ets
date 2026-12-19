import { mediaquery } from '@kit.ArkUI';
import { displaySync } from '@kit.ArkGraphics2D';
import { AudioVizManager } from 'common';
import { VizRenderer, fmtDb } from '../component/VizRenderer';
import { VizDock } from '../component/VizDock';
import { Motion } from '../component/Motion';
import { UiEnvService, WindowInsets } from '../services/UiEnvService';

// 全屏可视化（深色仪表盘）：顶栏 → 模式胶囊条 → 自适应图表卡 → 读数卡 / 电平表卡。
// 横屏左图右控、竖屏上图下卡，图表区域按 layoutWeight 铺满。
@Component
export struct VizView {
  @StorageProp('vizStreaming') @Watch('onStreamingChanged') streaming: boolean = false;
  @StorageProp('vizNrActive') nrActive: boolean = false;
  @StorageProp('appForeground') @Watch('onAppForegroundChanged') appForeground: boolean = true;
  @StorageProp('themeAccentRgb') @Watch('onAccentRgbChanged') accentRgb: string = '0,122,255';
  @StorageProp('themeAccent') accentHex: string = '#007AFF';
  @StorageLink('vizMode') @Watch('onModeChange') vizMode: number = 0;
  @StorageLink('vizMuted') muted: boolean = false;
  @State rmsText: string = '--';
  @State peakText: string = '--';
  @State tpText: string = '--';
  @State clipWarn: boolean = false;
  @State preRms: string = '--';
  @State prePeak: string = '--';
  @State preTp: string = '--';
  @State postTp: string = '--';
  @State statusBarPad: number = 44;
  @State isLandscape: boolean = false;
  @State modeOpacity: number = 1;
  @State modeScale: number = 1;
  @State backPressed: boolean = false;
  onExit: () => void = (): void => {};
  private viz: AudioVizManager | null = null;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private renderer: VizRenderer | null = null;
  private frameSync: displaySync.DisplaySync | null = null;
  private tickCount: number = 0;
  private orientationQuery: mediaquery.MediaQueryListener | null = null;
  private syncRunning: boolean = false;
  private idleDrawn: boolean = false;
  private frameSeq: number = 0;

  private accentColor(): string {
    return this.accentHex;
  }

  private accentSoft(alpha: number): string {
    return `rgba(${this.accentRgb},${alpha})`;
  }

  aboutToAppear(): void {
    const mgr = AppStorage.get<AudioVizManager>('vizMgr');
    if (mgr !== undefined) {
      this.viz = mgr;
    }
    this.renderer = new VizRenderer(this.context, null);
    this.renderer.setDark(true);
    this.renderer.setAccentRgb(this.accentRgb);
    this.frameSync = displaySync.create();
    this.frameSync.setExpectedFrameRateRange({ min: 30, max: 120, expected: 60 });
    this.frameSync.on('frame', (info: displaySync.IntervalInfo): void => {
      this.onTick();
    });
    this.updateFrameLoop();
    AppStorage.setOrCreate('vizPageActive', true);
    this.orientationQuery = this.getUIContext().getMediaQuery().matchMediaSync('(orientation: landscape)');
    this.isLandscape = this.orientationQuery.matches;
    this.orientationQuery.on('change', (result: mediaquery.MediaQueryResult) => {
      this.isLandscape = result.matches;
    });
    UiEnvService.getInstance().getInsets(this.getUIContext()).then((insets: WindowInsets): void => {
      this.statusBarPad = insets.top;
    });
  }

  aboutToDisappear(): void {
    this.stopFrameLoop();
    const sync = this.frameSync;
    if (sync !== null) {
      sync.off('frame');
      this.frameSync = null;
    }
    if (this.orientationQuery !== null) {
      this.orientationQuery.off('change');
      this.orientationQuery = null;
    }
    AppStorage.setOrCreate('vizPageActive', false);
  }

  private onStreamingChanged(): void {
    this.updateFrameLoop();
  }

  private onAppForegroundChanged(): void {
    this.updateFrameLoop();
  }

  private onAccentRgbChanged(): void {
    const r = this.renderer;
    if (r !== null) {
      r.setAccentRgb(this.accentRgb);
    }
  }

  private startFrameLoop(): void {
    const sync = this.frameSync;
    if (sync === null || this.syncRunning) {
      return;
    }
    sync.start();
    this.syncRunning = true;
  }

  private stopFrameLoop(): void {
    const sync = this.frameSync;
    if (sync === null || !this.syncRunning) {
      return;
    }
    sync.stop();
    this.syncRunning = false;
  }

  // 仅串流且前台时持续渲染（60fps 逐帧绘制）；其余情况画一帧静态占位后停循环。
  private updateFrameLoop(): void {
    if (this.frameSync === null) {
      return;
    }
    if (!this.appForeground) {
      this.stopFrameLoop();
      return;
    }
    if (this.streaming) {
      this.idleDrawn = false;
      this.startFrameLoop();
      return;
    }
    if (!this.idleDrawn) {
      this.startFrameLoop();
    } else {
      this.stopFrameLoop();
    }
  }

  private onTick(): void {
    const viz = this.viz;
    const renderer = this.renderer;
    if (viz === null || renderer === null) {
      return;
    }
    if (!this.appForeground) {
      return;
    }
    const w = Math.floor(this.context.width);
    const h = Math.floor(this.context.height);
    if (w <= 0 || h <= 0) {
      return;
    }
    if (!this.streaming) {
      if (this.idleDrawn) {
        this.stopFrameLoop();
        return;
      }
      this.idleDrawn = true;
      this.renderFrame(viz, renderer, w, h, false);
      this.resetTexts();
      this.stopFrameLoop();
      return;
    }
    // 60fps 逐帧绘制；FFT 每 3 帧推进一次（≈20Hz），读数约 10Hz 刷新。
    this.frameSeq = (this.frameSeq + 1) % 3;
    this.renderFrame(viz, renderer, w, h, true);
    this.tickCount++;
    if (this.tickCount % 6 === 0) {
      this.rmsText = fmtDb(viz.getRmsDb(true));
      this.peakText = fmtDb(viz.getPeakDb(true));
      this.tpText = fmtDb(viz.getTruePeakDb(true));
      this.clipWarn = viz.isClipping(true);
      this.preRms = fmtDb(viz.getRmsDb(false));
      this.prePeak = fmtDb(viz.getPeakDb(false));
      this.preTp = fmtDb(viz.getTruePeakDb(false));
      this.postTp = fmtDb(viz.getTruePeakDb(true));
    }
  }

  private resetTexts(): void {
    if (this.rmsText !== '--') {
      this.rmsText = '--';
      this.peakText = '--';
      this.tpText = '--';
      this.preRms = '--';
      this.prePeak = '--';
      this.preTp = '--';
      this.postTp = '--';
    }
    if (this.clipWarn) {
      this.clipWarn = false;
    }
  }

  private renderFrame(viz: AudioVizManager, renderer: VizRenderer, w: number, h: number,
    active: boolean): void {
    renderer.render(viz, {
      streaming: active,
      showBars: this.vizMode === 0,
      showWave: this.vizMode === 1,
      deco: this.vizMode === 2 ? 1 : (this.vizMode === 3 ? 2 : 0),
      nrActive: this.nrActive,
      w: w,
      h: h,
      scale: Math.min(w, h) / 150,
      pageMode: true,
      spectrum: active && this.vizMode === 0 && this.frameSeq === 0
    });
  }

  private onMeterReset(): void {
    const viz = this.viz;
    if (viz !== null) {
      viz.resetMeterLatch();
    }
    this.clipWarn = false;
  }

  private onClipTap(): void {
    const viz = this.viz;
    if (viz !== null) {
      viz.clearClipLatch();
    }
    this.clipWarn = false;
  }

  private close(): void {
    this.onExit();
  }

  // 模式切换过渡，先瞬时回落，再 springMotion 弹性回满，产生「缩一下再弹开」的非线性过场。
  private onModeChange(): void {
    this.modeOpacity = 0.55;
    this.modeScale = 0.985;
    this.getUIContext().animateTo({ curve: Motion.pop }, (): void => {
      this.modeOpacity = 1;
      this.modeScale = 1;
    });
  }

  private modeSubtitle(): string {
    if (this.vizMode === 0) {
      return '实时频谱 · 对数频率轴';
    }
    if (this.vizMode === 1) {
      return '最近 250ms 波形 · 参考线 -6/-12dB';
    }
    if (this.vizMode === 2) {
      return '前置 / 后置电平与峰值保持';
    }
    return '电平驱动的同心涟漪';
  }

  @Builder
  TopBar() {
    Row() {
      Stack() {
        Text('‹')
          .fontSize(26)
          .fontColor('#F2F2F7')
          .textAlign(TextAlign.Center)
      }
      .width(40)
      .height(40)
      .borderRadius(20)
      .backgroundColor('rgba(255,255,255,0.08)')
      .scale({ x: this.backPressed ? 0.88 : 1, y: this.backPressed ? 0.88 : 1 })
      .animation({ curve: Motion.pop })
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) {
          this.backPressed = true;
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.backPressed = false;
        }
      })
      .onClick(() => {
        this.close();
      })

      Column({ space: 1 }) {
        Text('可视化')
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor('#F2F2F7')
        Text('音频监控')
          .fontSize(10)
          .fontColor('#8E8E98')
      }
      .alignItems(HorizontalAlign.Start)
      .margin({ left: 10 })

      Blank()

      if (this.streaming) {
        Text(this.muted ? '已静音' : '静音')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.muted ? '#FF6A6A' : '#B8B8C2')
          .height(28)
          .padding({ left: 12, right: 12 })
          .borderRadius(14)
          .backgroundColor(this.muted ? 'rgba(255,106,106,0.16)' : 'rgba(255,255,255,0.08)')
          .onClick(() => {
            this.muted = !this.muted;
          })
        Row({ space: 5 }) {
          Circle({ width: 6, height: 6 })
            .fill('#34C759')
          Text('串流中')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor('#34C759')
        }
        .height(28)
        .padding({ left: 10, right: 12 })
        .borderRadius(14)
        .backgroundColor('rgba(52,199,89,0.14)')
        .margin({ left: 8 })
        .alignItems(VerticalAlign.Center)
      } else {
        Row({ space: 5 }) {
          Circle({ width: 6, height: 6 })
            .fill('#8E8E98')
          Text('等待音频')
            .fontSize(12)
            .fontColor('#9A9AA6')
        }
        .height(28)
        .padding({ left: 10, right: 12 })
        .borderRadius(14)
        .backgroundColor('rgba(255,255,255,0.06)')
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .padding({ left: 12, right: 16, top: this.statusBarPad + 4, bottom: 6 })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  ModeBar() {
    VizDock({
      selected: this.vizMode,
      onSelect: (index: number): void => {
        this.vizMode = index;
      }
    })
  }

  @Builder
  ChartBox() {
    Column() {
      Canvas(this.context)
        .width('100%')
        .layoutWeight(1)
        .opacity(this.modeOpacity)
        .scale({ x: this.modeScale, y: this.modeScale })
        .onAppear(() => {
          this.updateFrameLoop();
        })
        .onAreaChange((_oldArea: Area, _newArea: Area) => {
          this.updateFrameLoop();
        })
    }
    .width('100%')
    .height('100%')
    // 画布四周留白，避免图形与刻度文字贴住圆角边框。
    .padding(14)
    .borderRadius(20)
    .backgroundColor('#141419')
    .border({ width: 1, color: 'rgba(255,255,255,0.07)' })
    .clip(true)
  }

  @Builder
  ReadoutCard() {
    Column({ space: 10 }) {
      Row({ space: 12 }) {
        Column({ space: 2 }) {
          Text('当前电平')
            .fontSize(11)
            .fontColor('#8E8E98')
          Row({ space: 4 }) {
            Text(this.rmsText)
              .fontSize(34)
              .fontWeight(FontWeight.Bold)
              .fontColor('#F5F5F7')
            Text('dB RMS')
              .fontSize(12)
              .fontColor('#8E8E98')
              .margin({ bottom: 2 })
          }
          .alignItems(VerticalAlign.Bottom)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Column({ space: 6 }) {
          Row({ space: 6 }) {
            Text('峰值')
              .fontSize(10)
              .fontColor('#8E8E98')
            Text(`${this.peakText} dB`)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor('#E6E6EA')
          }
          Row({ space: 6 }) {
            Text('True Peak')
              .fontSize(10)
              .fontColor('#8E8E98')
            Text(`${this.tpText} dB`)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor('#E6E6EA')
          }
          if (this.clipWarn) {
            Text('检测到削波')
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FF6A6A')
          }
        }
        .alignItems(HorizontalAlign.End)
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)

      Row({ space: 6 }) {
        Text(this.modeSubtitle())
          .fontSize(10)
          .fontColor('#6E6E78')
          .maxLines(1)
          .layoutWeight(1)
        if (this.nrActive && (this.vizMode === 0 || this.vizMode === 1)) {
          Row({ space: 4 }) {
            Circle({ width: 5, height: 5 })
              .fill(this.accentColor())
            Text('亮=降噪后 · 暗=原始')
              .fontSize(10)
              .fontColor('#8E8E98')
          }
        }
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 12 })
    .borderRadius(18)
    .backgroundColor('rgba(255,255,255,0.05)')
    .border({ width: 1, color: 'rgba(255,255,255,0.07)' })
  }

  @Builder
  MeterCard(pre: boolean) {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Circle({ width: 6, height: 6 })
          .fill(pre ? '#8E8E98' : this.accentColor())
        Text(pre ? '前置 PRE' : '后置 POST')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor('#F2F2F7')
        Text(pre ? '降噪前' : '处理后')
          .fontSize(10)
          .fontColor('#8E8E98')
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row() {
        Text('RMS')
          .fontSize(11)
          .fontColor('#8E8E98')
        Blank()
        Text(`${pre ? this.preRms : this.rmsText} dB`)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor('#E6E6EA')
      }
      .width('100%')

      Row() {
        Text('峰值')
          .fontSize(11)
          .fontColor('#8E8E98')
        Blank()
        Text(`${pre ? this.prePeak : this.peakText} dB`)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor('#E6E6EA')
      }
      .width('100%')

      Row() {
        Text('True Peak')
          .fontSize(11)
          .fontColor('#8E8E98')
        Blank()
        Text(`${pre ? this.preTp : this.postTp} dB`)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.clipWarn && !pre ? '#FF6A6A' : '#E6E6EA')
      }
      .width('100%')
    }
    .layoutWeight(1)
    .padding(12)
    .borderRadius(14)
    .backgroundColor('rgba(255,255,255,0.05)')
    .border({ width: 1, color: 'rgba(255,255,255,0.07)' })
  }

  @Builder
  MeterExtras() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        this.MeterCard(true)
        this.MeterCard(false)
      }
      .width('100%')

      Row({ space: 8 }) {
        Text('重置表头')
          .fontSize(12)
          .fontColor('#D8D8DE')
          .height(34)
          .padding({ left: 16, right: 16 })
          .borderRadius(17)
          .backgroundColor('rgba(255,255,255,0.08)')
          .textAlign(TextAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            this.onMeterReset();
          })
        Text(this.clipWarn ? 'CLIP 已削波' : '削波清除')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.clipWarn ? '#FF6A6A' : '#9A9AA6')
          .height(34)
          .padding({ left: 16, right: 16 })
          .borderRadius(17)
          .border({ width: 1, color: this.clipWarn ? 'rgba(255,106,106,0.5)' : 'rgba(255,255,255,0.12)' })
          .backgroundColor(this.clipWarn ? 'rgba(255,106,106,0.14)' : 'rgba(255,255,255,0.04)')
          .textAlign(TextAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            this.onClipTap();
          })
        Blank()
        Text(`${this.rmsText} dB`)
          .fontSize(11)
          .fontColor('#8E8E98')
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
  }

  @Builder
  PortraitBody() {
    Column({ space: 12 }) {
      this.ModeBar()
      Column({ space: 12 }) {
        Column() {
          this.ChartBox()
        }
        .width('100%')
        .layoutWeight(1)

        if (this.vizMode === 2) {
          this.MeterExtras()
        } else {
          this.ReadoutCard()
        }
      }
      .width('100%')
      .layoutWeight(1)
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 20, right: 20, top: 8, bottom: 16 })
  }

  @Builder
  LandscapeBody() {
    Row({ space: 16 }) {
      Column() {
        this.ChartBox()
      }
      .layoutWeight(1)
      .height('100%')

      Column({ space: 12 }) {
        this.ModeBar()
        if (this.vizMode === 2) {
          this.MeterExtras()
        } else {
          this.ReadoutCard()
        }
      }
      .width(300)
      .height('100%')
      .justifyContent(FlexAlign.Center)
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: 20, right: 20, top: 4, bottom: 14 })
  }

  build() {
    Stack() {
      Column() {
        this.TopBar()
        if (this.isLandscape) {
          this.LandscapeBody()
        } else {
          this.PortraitBody()
        }
      }
      .width('100%')
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#07070A')
    .radialGradient({
      center: ['50%', '0%'],
      radius: '95%',
      colors: [[this.accentSoft(0.10), 0], ['#07070A', 1]]
    })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    // 与 Live VizCard 内频谱面板组成 vizGeo 一镜到底映射对（由 Live 侧互斥挂载驱动）。
    .geometryTransition('vizGeo')
  }
}
