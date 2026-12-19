import { mediaquery } from '@kit.ArkUI';
import { displaySync } from '@kit.ArkGraphics2D';
import { AudioVizManager } from 'common';
import { VizRenderer, VIZ_CARD_STRIP_H } from './VizRenderer';

// 仅串流且前台可见时驱动帧同步（30fps 回调、隔帧绘制 ≈15fps），退后台/熄屏/非串流时停止，
// 避免 60fps 常驻 Canvas 重绘与 FFT 持续占用 CPU/GPU（长时间直播发热的主因之一）。
@Component
export struct VizCanvas {
  @StorageProp('vizStreaming') @Watch('onStreamingChanged') streaming: boolean = false;
  // 串流卡跟随 VizPage 最后选择的显示内容（0 电平图 / 1 波形 / 2 电平表 / 3 涟漪），关闭 VizPage 后卡片图像同步替换。
  @StorageProp('vizMode') vizMode: number = 0;
  @StorageProp('vizNrActive') nrActive: boolean = false;
  @StorageProp('appForeground') @Watch('onAppForegroundChanged') appForeground: boolean = true;
  @StorageProp('vizPageActive') @Watch('onVizPageChanged') vizPageActive: boolean = false;
  @StorageProp('themeMode') @Watch('onThemeMode') themeMode: number = 0;
  @StorageProp('themeAccentRgb') @Watch('onAccentRgbChanged') accentRgb: string = '0,122,255';
  @State dbText: string = 'RMS -- dB · 峰值 -- dB';
  @State clipping: boolean = false;
  viz: AudioVizManager | null = null;
  @Prop canvasHeight: number = 130;
  showMetrics: boolean = true;
  forceDark: boolean = false;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private renderer: VizRenderer | null = null;
  private frameSync: displaySync.DisplaySync | null = null;
  private darkQuery: mediaquery.MediaQueryListener | null = null;
  private systemDark: boolean = false;
  private syncRunning: boolean = false;
  private idleDrawn: boolean = false;
  private frameSeq: number = 0;

  aboutToAppear(): void {
    this.renderer = new VizRenderer(this.context, (text: string, clip: boolean): void => {
      if (this.dbText !== text) {
        this.dbText = text;
      }
      if (this.clipping !== clip) {
        this.clipping = clip;
      }
    });
    const listener = this.getUIContext().getMediaQuery().matchMediaSync('(prefers-color-scheme: dark)');
    this.systemDark = listener.matches;
    this.applyDark();
    this.renderer.setAccentRgb(this.accentRgb);
    listener.on('change', (result: mediaquery.MediaQueryResult) => {
      this.systemDark = result.matches;
      this.applyDark();
    });
    this.darkQuery = listener;
    this.frameSync = displaySync.create();
    // 实测 15fps 肉眼偏卡，恢复 60fps 绘制（仅绘制，FFT 推进降为每 3 帧一次 ≈20Hz），
    // 电平/涟漪动画保持 60fps 跟手，FFT 降频以控制功耗。
    this.frameSync.setExpectedFrameRateRange({ min: 30, max: 120, expected: 60 });
    this.frameSync.on('frame', (info: displaySync.IntervalInfo): void => {
      this.onTick();
    });
    this.updateFrameLoop();
  }

  aboutToDisappear(): void {
    this.stopFrameLoop();
    const sync = this.frameSync;
    if (sync !== null) {
      sync.off('frame');
      this.frameSync = null;
    }
    if (this.darkQuery !== null) {
      this.darkQuery.off('change');
      this.darkQuery = null;
    }
  }

  private onStreamingChanged(): void {
    this.updateFrameLoop();
  }

  private onAppForegroundChanged(): void {
    this.updateFrameLoop();
  }

  private onVizPageChanged(): void {
    this.updateFrameLoop();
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

  // 帧循环开关，前台可见且串流时持续运行；非串流/被 VizPage 覆盖时只画一帧占位就停；退后台彻底停。
  private updateFrameLoop(): void {
    if (this.frameSync === null) {
      return;
    }
    if (!this.appForeground || this.vizPageActive) {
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

  private onThemeMode(): void {
    this.applyDark();
  }

  private onAccentRgbChanged(): void {
    const r = this.renderer;
    if (r !== null) {
      r.setAccentRgb(this.accentRgb);
    }
  }

  private composeDark(): boolean {
    if (this.forceDark) {
      return true;
    }
    if (this.themeMode === 1) {
      return false;
    }
    if (this.themeMode === 2) {
      return true;
    }
    return this.systemDark;
  }

  private applyDark(): void {
    const r = this.renderer;
    if (r !== null) {
      r.setDark(this.composeDark());
    }
  }

  private renderCard(viz: AudioVizManager, renderer: VizRenderer, w: number, h: number,
    active: boolean): void {
    const dh = h - VIZ_CARD_STRIP_H;
    const mode = this.vizMode;
    const deco = mode === 2 ? 1 : (mode === 3 ? 2 : 0);
    // 卡片按 vizMode 渲染对应视图（电平图/波形/电平表/涟漪），仅频谱图需要 FFT 前推。
    renderer.render(viz, {
      streaming: active,
      showBars: mode === 0,
      showWave: mode === 1,
      deco: deco,
      nrActive: this.nrActive,
      w: w,
      h: dh,
      scale: Math.min(w, dh) / 150,
      pageMode: false,
      spectrum: active && mode === 0 && this.frameSeq === 0
    });
    renderer.drawLiveStrip(viz, w, h);
  }

  private onTick(): void {
    const viz = this.viz;
    const renderer = this.renderer;
    if (viz === null || renderer === null) {
      return;
    }
    if (!this.appForeground || this.vizPageActive) {
      return;
    }
    const w = Math.floor(this.context.width);
    const h = Math.floor(this.context.height);
    if (w <= 0 || h <= VIZ_CARD_STRIP_H) {
      return;
    }
    if (!this.streaming) {
      if (this.idleDrawn) {
        this.stopFrameLoop();
        return;
      }
      this.idleDrawn = true;
      this.renderCard(viz, renderer, w, h, false);
      this.stopFrameLoop();
      return;
    }
    // 60fps 逐帧绘制；FFT 每 3 帧推进一次（≈20Hz）。
    this.frameSeq = (this.frameSeq + 1) % 3;
    this.renderCard(viz, renderer, w, h, true);
  }

  build() {
    Column({ space: 8 }) {
      Canvas(this.context)
        .width('100%')
        .height(this.canvasHeight)
        // 横竖屏切换会重建画布，onAppear/onAreaChange 时重新校准帧循环与绘制，避免动画窗口空屏。
        .onAppear(() => {
          this.updateFrameLoop();
        })
        .onAreaChange((_oldArea: Area, _newArea: Area) => {
          this.updateFrameLoop();
        })

      if (this.showMetrics) {
        Row() {
          Text('削波')
            .fontSize(10)
            .fontColor(this.clipping ? $r('app.color.danger') : $r('app.color.clip_idle'))
          Text(this.dbText)
            .fontSize(10)
            .fontColor($r('app.color.text_secondary'))
            .layoutWeight(1)
            .maxLines(1)
            .margin({ left: 8 })
        }
        .width('100%')
      }
    }
    .width('100%')
  }
}
