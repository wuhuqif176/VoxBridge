import { mediaquery } from '@kit.ArkUI';
import { StreamService, StartResult } from '../services/StreamService';
import { UiEnvService, InsetsListener, WindowInsets } from '../services/UiEnvService';
import { MicLogger } from 'common';
import { Mat } from '../component/Materials';
import { Motion } from '../component/Motion';
import { VizPanel } from '../component/VizPanel';
import { VizView } from './VizPage';
// 入场错落仅保留延迟，曲线统一使用 Motion.enter 弹簧。

const LIVE_CONTENT_FADE_DELAY_MS = 130;

// 入场 stagger 步进，状态区/控制区在上栏之后依次延迟浮现，形成错落节奏。
const LIVE_STAGGER_STEP_MS = 60;

// 全屏深色串流页，由 Connect 通过 bindContentCover 承载，VizCard 为一镜到底锚点。
// 白字与 60% 白为固定色值，不随主题切换；状态行在 @Builder 内直接读取 this 状态，保证 500ms 状态刷新即时生效。
// VizCard 为 geometryTransition('liveCard') 的 anchor 端，与 Connect 的 mini 条（follow 端）成对实现一镜到底。
@Component
export struct LiveView {
  @StorageProp('themeAccent') accentHex: string = '#007AFF';
  @StorageProp('themeAccentRgb') accentRgb: string = '0,122,255';

  private accentColor(): string {
    return this.accentHex;
  }

  private accentSoft(alpha: number): string {
    return `rgba(${this.accentRgb},${alpha})`;
  }

  @StorageLink('pcIp') hostIp: string = '';
  @StorageLink('pcPort') hostPort: string = '9000';
  @StorageLink('vizMuted') muted: boolean = false;
  @StorageProp('vizStreaming') streaming: boolean = false;
  @StorageProp('micOccupied') micOccupied: boolean = false;
  @StorageProp('statConn') statConn: string = '未连接';
  @StorageProp('statRecord') statRecord: string = '空闲';
  @StorageProp('statBytes') statBytes: string = '0 B';
  @StorageProp('statQueue') statQueue: string = '队列 0 块 · 丢弃 0 块';
  @StorageProp('netQuality') netQuality: string = 'good';
  @StorageProp('rateDowngraded') rateDowngraded: boolean = false;
  @StorageProp('statElapsedSec') elapsedSec: number = 0;
  @StorageProp('statLossPct') lossPct: number = 0;
  @StorageProp('statQueueLen') queueLen: number = 0;
  // 直播配置 sheet 改只读摘要，读取当前音频配置快照，完整编辑统一在设置页「音频」组。
  @StorageProp('cfgSource') sourceChoice: number = 0;
  @StorageProp('cfgRate') rateChoice: number = 0;
  @StorageProp('cfgBits') bitsChoice: number = 0;
  @StorageProp('cfgChannels') channelChoice: number = 0;
  @StorageProp('cfgNr') nrChoice: number = 0;
  @StorageProp('cfgProNr') proNrMode: boolean = false;
  @StorageProp('cfgDfStrength') dfStrength: number = 0;
  @StorageProp('cfgNoisy') noisyEnvPreset: boolean = false;
  @StorageProp('cfgGainDb') gainDb: number = 0;
  @StorageProp('cfgLimiterOn') limiterOn: boolean = true;
  @StorageProp('cfgEqBypass') eqBypass: boolean = true;
  @StorageProp('cfgEqPreset') eqPreset: string = 'flat';
  @State configOpen: boolean = false;
  @State vizOpen: boolean = false;
  @State topPad: number = 0;
  @State leftPad: number = 0;
  @State rightPad: number = 0;
  @State landCardH: number = 260;
  @State isLandscape: boolean = false;
  onExit: () => void = (): void => {};
  onOpenSettings: () => void = (): void => {};
  private actionLock: boolean = false;
  private orientationQuery: mediaquery.MediaQueryListener | null = null;
  private insetsListener: InsetsListener = (insets: WindowInsets): void => {
    this.applyInsets(insets);
  };
  private svc: StreamService = StreamService.getInstance();

  aboutToAppear(): void {
    MicLogger.info('LiveView appear');
    this.svc.setLiveVisible(true);
    UiEnvService.getInstance().setSystemBarLightContent(true);
    this.queryTopPad();
    this.orientationQuery = this.getUIContext().getMediaQuery().matchMediaSync('(orientation: landscape)');
    this.isLandscape = this.orientationQuery.matches;
    this.orientationQuery.on('change', (result: mediaquery.MediaQueryResult) => {
      this.isLandscape = result.matches;
    });
  }

  // 状态栏保持全局沉浸隐藏（不显示时间），顶部以 TYPE_SYSTEM/TYPE_CUTOUT 挖孔避让高度补偿内边距；
  // 避让区度量与 avoidAreaChange 订阅统一由 UiEnvService 提供（全局一份窗口监听）。
  private queryTopPad(): void {
    const env = UiEnvService.getInstance();
    env.getInsets(this.getUIContext()).then((insets: WindowInsets): void => {
      this.applyInsets(insets);
    });
    env.addInsetsListener(this.insetsListener);
  }

  private applyInsets(insets: WindowInsets): void {
    this.topPad = insets.top;
    // 横屏下左右避让（曲面屏边缘/侧边状态栏）由 leftPad/rightPad 补偿，配合 expandSafeArea 保证内容不贴死屏幕边缘。
    if (insets.left !== this.leftPad) {
      this.leftPad = insets.left;
    }
    if (insets.right !== this.rightPad) {
      this.rightPad = insets.right;
    }
  }

  aboutToDisappear(): void {
    this.svc.setLiveVisible(false);
    UiEnvService.getInstance().removeInsetsListener(this.insetsListener);
    if (this.orientationQuery !== null) {
      this.orientationQuery.off('change');
      this.orientationQuery = null;
    }
    // 无窗口级操作，状态栏在直播全程保持全局沉浸隐藏，
    // 宿主 bindContentCover onDisappear 仅恢复字色（纯 setWindowSystemBarProperties，无布局影响）。
  }

  private hostText(): string {
    return `${this.hostIp}:${this.hostPort}`;
  }

  // 直播时长 mm:ss（数据源 statElapsedSec，publishStats 500ms 周期刷新）。
  private elapsedText(): string {
    const total = Math.max(0, Math.floor(this.elapsedSec));
    const mm = Math.floor(total / 60);
    const ss = total % 60;
    const mmText = mm < 10 ? `0${mm}` : `${mm}`;
    const ssText = ss < 10 ? `0${ss}` : `${ss}`;
    return `${mmText}:${ssText}`;
  }

  private qualityLabel(): string {
    if (this.netQuality === 'good') {
      return '优';
    }
    if (this.netQuality === 'fair') {
      return '中';
    }
    return '弱';
  }

  private qualityColor(): string {
    if (this.netQuality === 'good') {
      return '#34C759';
    }
    if (this.netQuality === 'fair') {
      return '#FF9500';
    }
    return '#FF6A6A';
  }

  // 串流质量口径以丢包率为主（≥5% 弱、≥1% 中、其余优），徽章同时展示当前丢包率与网络评级。
  private qualityChipText(): string {
    const loss = `丢包 ${this.lossPct.toFixed(1)}%`;
    if (this.netQuality === 'weak' && this.rateDowngraded) {
      return `网络 弱 · ${loss} · 16kHz`;
    }
    return `网络 ${this.qualityLabel()} · ${loss}`;
  }

  private qualityChipBg(): string {
    if (this.netQuality === 'good') {
      return 'rgba(52,199,89,0.1)';
    }
    if (this.netQuality === 'fair') {
      return 'rgba(255,149,0,0.1)';
    }
    return 'rgba(255,106,106,0.1)';
  }

  // VizPage 以 Stack overlay 承载，避免嵌套 bindContentCover 的兼容问题。
  private openViz(): void {
    this.getUIContext().animateTo({ curve: Motion.enter }, (): void => {
      this.vizOpen = true;
    });
  }

  private closeViz(): void {
    this.getUIContext().animateTo({ curve: Motion.enter }, (): void => {
      this.vizOpen = false;
    });
  }

  private toggleMute(): void {
    this.muted = !this.muted;
  }

  private onClipTap(): void {
    this.svc.getVizManager().clearClipLatch();
  }

  private async doDisconnect(): Promise<void> {
    if (this.actionLock) {
      return;
    }
    this.actionLock = true;
    await this.svc.stop();
    this.actionLock = false;
    this.onExit();
  }

  private async retryStart(): Promise<void> {
    if (this.actionLock) {
      return;
    }
    this.actionLock = true;
    const result = await this.svc.start(this.hostIp, this.hostPort);
    this.actionLock = false;
    if (result !== StartResult.OK) {
      try {
        this.getUIContext().getPromptAction().showToast({
          message: StreamService.resultText(result),
          duration: 2500,
          systemMaterial: Mat.toast
        });
      } catch (error) {
        // 提示展示失败时忽略，不影响主流程
      }
    }
  }

  @Builder
  TopBar() {
    Row() {
      Stack() {
        SymbolGlyph($r('sys.symbol.chevron_down'))
          .fontSize(22)
          .fontColor(['#F2F2F7'])
      }
      .width(40)
      .height(40)
      .borderRadius(20)
      .backgroundColor('rgba(255,255,255,0.08)')
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .onClick(() => {
        this.onExit();
      })

      Column({ space: 1 }) {
        Text('串流')
          .fontSize(18)
          .fontWeight(FontWeight.Medium)
          .fontColor('#F2F2F7')
        Text(this.hostText())
          .fontSize(11)
          .fontColor('#8E8E98')
          .maxLines(1)
          .constraintSize({ maxWidth: this.isLandscape ? 110 : 180 })
      }
      .alignItems(HorizontalAlign.Start)
      .margin({ left: 10 })
      .layoutWeight(1)

      Row({ space: 5 }) {
        Circle({ width: 6, height: 6 })
          .fill(this.streaming ? '#34C759' : '#8E8E98')
        Text(this.streaming ? '串流中' : '未连接')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.streaming ? '#34C759' : '#9A9AA6')
      }
      .height(28)
      .padding({ left: 10, right: 12 })
      .borderRadius(14)
      .backgroundColor(this.streaming ? 'rgba(52,199,89,0.14)' : 'rgba(255,255,255,0.06)')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 12, right: 16, top: this.topPad + 4, bottom: 6 })
    .alignItems(VerticalAlign.Center)
    .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 10 }))
      .animation({ curve: Motion.enter, delay: LIVE_CONTENT_FADE_DELAY_MS }))
  }

  @Builder
  OccupiedBanner() {
    if (this.micOccupied) {
      Row({ space: 10 }) {
        Text('麦克风被其他应用占用')
          .fontSize(13)
          .fontColor(Color.White)
          .layoutWeight(1)
        Text('重试')
          .fontSize(13)
          .fontColor(Color.White)
          .height(40)
          .padding({ left: 14, right: 14 })
          .borderRadius(20)
          .backgroundColor($r('app.color.danger'))
          .onClick(() => {
            this.retryStart();
          })
      }
      .width('100%')
      .padding(12)
      .borderRadius(15)
      .border({ width: 1, color: $r('app.color.danger') })
      .backgroundColor('#33FF6A6A')
    }
  }

  // 外层 Stack 为 Connect 页 MiniLiveBar 的一镜到底 anchor 端（liveCard）；
  // 内层频谱面板为 Viz 全屏页的一镜到底另一端（vizGeo），打开 VizPage 时本节点卸载，
  // 与 VizView 根节点互斥出现完成共享元素展开；关闭时反向回归。
  @Builder
  VizCard() {
    Stack({ alignContent: Alignment.TopEnd }) {
      if (!this.vizOpen) {
        Column() {
          VizPanel({
            viz: this.svc.getVizManager(),
            canvasHeight: this.isLandscape ? this.landCardH : 300,
            forceDark: true
          })
        }
        .width('100%')
        .geometryTransition('vizGeo')
      }
      Row({ space: 8 }) {
        Text('CLIP')
          .fontSize(9)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FF6A6A')
          .letterSpacing(1)
          .height(22)
          .padding({ left: 9, right: 9 })
          .borderRadius(11)
          .border({ width: 1, color: 'rgba(255,106,106,0.4)' })
          .backgroundColor('rgba(255,106,106,0.14)')
          .textAlign(TextAlign.Center)
          .onClick(() => {
            this.onClipTap();
          })
        Stack() {
          SymbolGlyph($r('sys.symbol.arrow_up_left_and_arrow_down_right'))
            .fontSize(18)
            .fontColor([Color.White])
        }
        .width(36)
        .height(36)
        .borderRadius(18)
        .clip(true)
        .backgroundColor('rgba(255,255,255,0.12)')
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.88 })
        .onClick(() => {
          this.openViz();
        })
      }
      .padding({ top: 10, right: 10 })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .borderRadius(20)
    .border({ width: 1, color: 'rgba(255,255,255,0.08)' })
    .backgroundColor('#141419')
    .clip(true)
    .geometryTransition('liveCard')
    .transition(TransitionEffect.opacity(0.99))
    .id('liveVizCard')
  }

  // LIVE 指示点改为静态双层圆点，原 iterations:-1 呼吸动画会以 60fps 永久占用渲染线程，
  // 是空闲/长时间直播发热的固定开销来源，去除后由 Canvas 自身的低帧率更新承担动态表现。
  @Builder
  LiveDot() {
    Stack() {
      Circle({ width: 12, height: 12 })
        .fill('rgba(52,199,89,0.28)')
        .opacity(this.streaming ? 1 : 0)
      Circle({ width: 8, height: 8 })
        .fill(this.streaming ? $r('app.color.live_green') : '#66FFFFFF')
    }
    .width(12)
    .height(12)
  }

  @Builder
  LiveLabel() {
    Row({ space: 6 }) {
      this.LiveDot()
      Text(this.streaming ? '串流中' : '未连接')
        .fontSize(12)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.streaming ? $r('app.color.live_green') : '#99FFFFFF')
    }
    .height(20)
  }

  @Builder
  StatusPanel() {
    Column({ space: 12 }) {
      Row({ space: 10 }) {
        Column({ space: 4 }) {
          this.LiveLabel()
          Text(this.elapsedText())
            .fontSize(32)
            .fontWeight(FontWeight.Bold)
            .fontColor('#F5F5F7')
            .maxLines(1)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.qualityChipText())
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.qualityColor())
          .height(28)
          .padding({ left: 10, right: 10 })
          .borderRadius(14)
          .backgroundColor(this.qualityChipBg())
          .textAlign(TextAlign.Center)
          .maxLines(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)

      Text(this.statRecord)
        .fontSize(12)
        .fontColor('#A8A8B2')
        .maxLines(1)
        .width('100%')

      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text('已发送')
            .fontSize(10)
            .fontColor('#6E6E78')
          Text(this.statBytes)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor('#E6E6EA')
            .maxLines(1)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .padding(10)
        .borderRadius(12)
        .backgroundColor('rgba(255,255,255,0.05)')

        Column({ space: 2 }) {
          Text('丢包率')
            .fontSize(10)
            .fontColor('#6E6E78')
          Text(`${this.lossPct.toFixed(1)}%`)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.qualityColor())
            .maxLines(1)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .padding(10)
        .borderRadius(12)
        .backgroundColor('rgba(255,255,255,0.05)')

        Column({ space: 2 }) {
          Text('发送队列')
            .fontSize(10)
            .fontColor('#6E6E78')
          Text(`${this.queueLen} 块`)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor('#E6E6EA')
            .maxLines(1)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .padding(10)
        .borderRadius(12)
        .backgroundColor('rgba(255,255,255,0.05)')
      }
      .width('100%')

      Text(this.statConn)
        .fontSize(11)
        .fontColor('#6E6E78')
        .maxLines(1)
        .width('100%')
    }
    .width('100%')
    .padding(14)
    .borderRadius(18)
    .backgroundColor('rgba(255,255,255,0.045)')
    .border({ width: 1, color: 'rgba(255,255,255,0.07)' })
    .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 12 }))
      .animation({ curve: Motion.enter, delay: LIVE_CONTENT_FADE_DELAY_MS + LIVE_STAGGER_STEP_MS }))
  }

  @Builder
  ControlRow() {
    Row() {
      Column() {
        Row({ space: 5 }) {
          Circle({ width: 4.5, height: 4.5 })
            .fill('#F2F2F7')
          Circle({ width: 4.5, height: 4.5 })
            .fill('#F2F2F7')
          Circle({ width: 4.5, height: 4.5 })
            .fill('#F2F2F7')
        }
        .justifyContent(FlexAlign.Center)
      }
      .width(48)
      .height(48)
      .borderRadius(24)
      .backgroundColor('rgba(255,255,255,0.08)')
      .justifyContent(FlexAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
      .onClick(() => {
        this.configOpen = true;
      })

      Stack() {
        SymbolGlyph($r('sys.symbol.phone_down_fill'))
          .fontSize(26)
          .fontColor([Color.White])
      }
      .width(62)
      .height(62)
      .borderRadius(31)
      .backgroundColor('#FF5D5D')
      .shadow({ radius: 18, color: 'rgba(255,93,93,0.35)', offsetY: 6 })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .onClick(() => {
        this.doDisconnect();
      })

      Column() {
        SymbolGlyph(this.muted ? $r('sys.symbol.speaker_slash') : $r('sys.symbol.speaker'))
          .fontSize(24)
          .fontColor([this.muted ? '#FF6A6A' : '#F2F2F7'])
      }
      .width(48)
      .height(48)
      .borderRadius(24)
      .backgroundColor(this.muted ? 'rgba(255,106,106,0.16)' : 'rgba(255,255,255,0.08)')
      .justifyContent(FlexAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
      .onClick(() => {
        this.toggleMute();
      })
    }
    .width('100%')
    .padding({ left: 28, right: 28 })
    .margin({ bottom: this.isLandscape ? 10 : 22 })
    .justifyContent(FlexAlign.SpaceBetween)
    .alignItems(VerticalAlign.Center)
    .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: 14 }))
      .animation({ curve: Motion.enter, delay: LIVE_CONTENT_FADE_DELAY_MS + LIVE_STAGGER_STEP_MS * 2 }))
  }

  private sheetSourceText(): string {
    if (this.sourceChoice === 1) {
      return '原始 MIC';
    }
    if (this.sourceChoice === 2) {
      return '语音识别';
    }
    if (this.sourceChoice === 3) {
      return '语音消息（可降噪）';
    }
    return '通话增强';
  }

  private sheetParamText(): string {
    const rate = this.rateChoice === 1 ? '48kHz' : '16kHz';
    let bits = '16bit';
    if (this.bitsChoice === 1) {
      bits = '24bit';
    } else if (this.bitsChoice === 2) {
      bits = '32bit';
    }
    const ch = this.channelChoice === 1 ? '立体声' : '单声道';
    return `${rate} · ${bits} · ${ch}`;
  }

  private sheetNrText(): string {
    if (this.noisyEnvPreset) {
      return '嘈杂环境模式（DF3 极致 + 人声降噪）';
    }
    if (this.proNrMode) {
      let tier = '标准';
      if (this.dfStrength === 1) {
        tier = '增强';
      } else if (this.dfStrength === 2) {
        tier = '极致';
      }
      return `DeepFilterNet3 神经网络降噪 · ${tier}`;
    }
    if (this.nrChoice === 1) {
      return '标准降噪';
    }
    if (this.nrChoice === 2) {
      return '人声降噪';
    }
    if (this.nrChoice === 3) {
      return '高保真降噪';
    }
    return '设备默认';
  }

  private sheetGainText(): string {
    const sign = this.gainDb > 0 ? '+' : '';
    return `${sign}${this.gainDb.toFixed(1)} dB · LIMIT ${this.limiterOn ? '开' : '关'}`;
  }

  private sheetEqText(): string {
    if (this.eqBypass) {
      return '已旁通';
    }
    if (this.eqPreset === 'voice') {
      return '已启用 · 预设 人声增强';
    }
    if (this.eqPreset === 'lowcut') {
      return '已启用 · 预设 低切防喷';
    }
    if (this.eqPreset === 'bright') {
      return '已启用 · 预设 明亮';
    }
    if (this.eqPreset === 'flat') {
      return '已启用 · 预设 平直';
    }
    return '已启用 · 自定义';
  }

  private openSettings(): void {
    MicLogger.info('live sheet: open settings');
    this.configOpen = false;
    this.onOpenSettings();
  }

  // 直播中配置改为只读摘要（五要素），完整编辑入口统一收敛到设置页「音频」组，
  // 避免直播页与设置页两套编辑面板并存、层级重复。
  @Builder
  ConfigSheet() {
    Column() {
      Column({ space: 2 }) {
        Text('串流配置')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor('#F0F0F2')
        Text('串流中只读 · 完整编辑请前往设置')
          .fontSize(12)
          .fontColor('#8E8E96')
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .padding({ left: 20, right: 20, top: 16, bottom: 10 })

      Scroll() {
        Column({ space: 10 }) {
          Row() {
            Text('音源')
              .fontSize(13)
              .fontColor('#8E8E96')
            Blank()
            Text(this.sheetSourceText())
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor('#F0F0F2')
              .maxLines(1)
          }
          .width('100%')
          .height(46)
          .padding({ left: 14, right: 14 })
          .borderRadius(12)
          .backgroundColor('#14FFFFFF')

          Row() {
            Text('音频参数')
              .fontSize(13)
              .fontColor('#8E8E96')
            Blank()
            Text(this.sheetParamText())
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor('#F0F0F2')
              .maxLines(1)
          }
          .width('100%')
          .height(46)
          .padding({ left: 14, right: 14 })
          .borderRadius(12)
          .backgroundColor('#14FFFFFF')

          Row() {
            Text('降噪')
              .fontSize(13)
              .fontColor('#8E8E96')
            Blank()
            Text(this.sheetNrText())
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor('#F0F0F2')
              .maxLines(1)
              .constraintSize({ maxWidth: 210 })
          }
          .width('100%')
          .height(46)
          .padding({ left: 14, right: 14 })
          .borderRadius(12)
          .backgroundColor('#14FFFFFF')

          Row() {
            Text('输入增益')
              .fontSize(13)
              .fontColor('#8E8E96')
            Blank()
            Text(this.sheetGainText())
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor('#F0F0F2')
              .maxLines(1)
          }
          .width('100%')
          .height(46)
          .padding({ left: 14, right: 14 })
          .borderRadius(12)
          .backgroundColor('#14FFFFFF')

          Row() {
            Text('参数均衡器')
              .fontSize(13)
              .fontColor('#8E8E96')
            Blank()
            Text(this.sheetEqText())
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor('#F0F0F2')
              .maxLines(1)
              .constraintSize({ maxWidth: 210 })
          }
          .width('100%')
          .height(46)
          .padding({ left: 14, right: 14 })
          .borderRadius(12)
          .backgroundColor('#14FFFFFF')

          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.gearshape'))
              .fontSize(16)
              .fontColor([Color.White])
            Text('前往设置修改')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(Color.White)
          }
          .width('100%')
          .height(48)
          .justifyContent(FlexAlign.Center)
          .borderRadius(14)
          .backgroundColor(this.accentColor())
          .margin({ top: 6 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            this.openSettings();
          })

          Text('串流中修改音源 / 参数会触发采集短暂重启，其余参数实时生效。')
            .fontSize(12)
            .fontColor('#8E8E96')
            .width('100%')
            .margin({ top: 2 })
        }
        .width('100%')
        .padding({ left: 20, right: 20, bottom: 32 })
      }
      .width('100%')
      .layoutWeight(1)
      .scrollable(ScrollDirection.Vertical)
      .edgeEffect(EdgeEffect.Spring)
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  VizCover() {
    VizView({ onExit: (): void => {
      this.closeViz();
    } })
  }

  // 横屏布局，左侧视觉卡自适应铺满（VizCard 居中），右侧 4 成宽度为顶栏 + 状态面板 + 控制行；
  // 左右安全区由 leftPad/rightPad 避让区实测 + expandSafeArea 保证不贴死屏幕边缘。
  @Builder
  LandscapeBody() {
    Row({ space: 16 }) {
      Column() {
        this.VizCard()
      }
      .layoutWeight(6)
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const h = newArea.height;
        if (typeof h === 'number' && h > 200) {
          const target = Math.max(140, Math.min(460, h - 42));
          if (Math.abs(target - this.landCardH) > 1) {
            this.landCardH = target;
          }
        }
      })

      Column() {
        this.TopBar()
        Column() {
          this.StatusPanel()
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)

        this.ControlRow()
      }
      .layoutWeight(4)
      .height('100%')
    }
    .width('100%')
    .height('100%')
    .padding({
      left: Math.max(16, this.leftPad),
      right: Math.max(16, this.rightPad)
    })
  }

  @Builder
  PortraitBody() {
    Column() {
      this.TopBar()
      Scroll() {
        Column({ space: 14 }) {
          this.OccupiedBanner()
          this.VizCard()
          this.StatusPanel()
        }
        .width('100%')
        .constraintSize({ maxWidth: 500 })
        .padding({ left: 20, right: 20, top: 4, bottom: 20 })
      }
      .width('100%')
      .layoutWeight(1)
      .align(Alignment.Top)
      .scrollable(ScrollDirection.Vertical)
      .edgeEffect(EdgeEffect.Spring)
      .scrollBar(BarState.Off)
      this.ControlRow()
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Stack() {
      if (this.isLandscape) {
        this.LandscapeBody()
      } else {
        this.PortraitBody()
      }

      if (this.vizOpen) {
        this.VizCover()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#07070A')
    .radialGradient({
      center: ['50%', '0%'],
      radius: '120%',
      // 串流页氛围光与 VizPage / 主界面统一跟随主题色（themeAccent），不再固定蓝黑。
      colors: [[this.accentSoft(0.16), 0], ['#07070A', 1]]
    })
    .expandSafeArea([SafeAreaType.SYSTEM], this.isLandscape
      ? [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END]
      : [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .bindSheet($$this.configOpen, this.ConfigSheet(), {
      preferType: SheetType.CENTER,
      height: 480,
      dragBar: true,
      showClose: false,
      backgroundColor: '#FF1E1E20'
    })
  }
}
