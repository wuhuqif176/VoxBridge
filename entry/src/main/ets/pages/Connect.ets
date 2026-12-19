import { common } from '@kit.AbilityKit';
import { mediaquery, uiMaterial } from '@kit.ArkUI';
import { HdsTabs, HdsTabsController, hdsMaterial } from '@kit.UIDesignKit';
import { NetInfoService, MicLogger } from 'common';
import { StreamService, StartResult } from '../services/StreamService';
import { LanDiscoveryService, DiscoveredDevice } from '../services/LanDiscoveryService';
import { UiEnvService, WindowInsets } from '../services/UiEnvService';
import { ConfigSections } from '../component/ConfigSections';
import { Mat } from '../component/Materials';
import { Motion } from '../component/Motion';
import { SettingsView } from './Settings';
import { LiveView } from './Live';
import { WelcomeView } from './Welcome';

const TAB_BAR_H = 56;

@Entry
@Component
struct Connect {
  @StorageProp('themeAccent') accentHex: string = '#007AFF';
  @StorageProp('themeAccentRgb') accentRgb: string = '0,122,255';

  private accentColor(): string {
    return this.accentHex;
  }

  private accentSoft(alpha: number): string {
    return `rgba(${this.accentRgb},${alpha})`;
  }

  @StorageLink('pcIp') ipInput: string = '';
  @StorageLink('pcPort') portInput: string = '9000';
  @StorageProp('streamBusy') streamBusy: string = 'idle';
  @StorageProp('micOccupied') micOccupied: boolean = false;
  @StorageProp('netOnline') netOnline: boolean = false;
  @StorageProp('netBearer') netBearer: string = 'unknown';
  @StorageProp('netQuality') netQuality: string = 'good';
  @StorageProp('themeMode') @Watch('onThemeModeChanged') themeMode: number = 0;
  // 跟踪「弹层与提示材质」档位，变化时重建本页读取最新 Mat.sheet（端点编辑半模态下次打开生效）。
  @StorageProp('cfgMaterialLevel') materialLevel: number = 1;
  @StorageProp('probing') probing: boolean = false;
  @StorageProp('statConn') statConn: string = '未连接';
  @StorageProp('statRecord') statRecord: string = '空闲';
  @State welcomed: number = -1;
  @State currentTab: number = 0;
  @State localIp: string = '...';
  @State sheetOpen: boolean = false;
  @State ipDraft: string = '';
  @State portDraft: string = '';
  @State sheetError: string = '';
  @StorageProp('rxKind') rxKind: string = 'harmonymic';
  @State rxKindDraft: string = 'harmonymic';
  @State liveOpen: boolean = false;
  @State cfgPopOpen: boolean = false;
  @State topPad: number = 0;
  @State bottomPad: number = 0;
  // 底部导航使用 HdsTabs，控制器由组件持有；悬浮样式与沉浸材质由 HdsTabs 提供。
  private tabsController: HdsTabsController = new HdsTabsController();
  private startLock: boolean = false;
  private darkQuery: mediaquery.MediaQueryListener | null = null;
  private systemDark: boolean = false;
  private svc: StreamService = StreamService.getInstance();
  private discovery: LanDiscoveryService = LanDiscoveryService.getInstance();
  @State nearbyDevices: DiscoveredDevice[] = [];
  @State discovering: boolean = false;

  aboutToAppear(): void {
    this.refreshLocalIp();
    this.svc.hasWelcomed().then((seen: boolean) => {
      if (seen) {
        this.welcomed = 1;
      } else {
        this.welcomed = 0;
      }
    });
    const listener = this.getUIContext().getMediaQuery().matchMediaSync('(prefers-color-scheme: dark)');
    this.systemDark = listener.matches;
    listener.on('change', (result: mediaquery.MediaQueryResult) => {
      this.systemDark = result.matches;
      this.restoreSystemBar();
    });
    this.darkQuery = listener;
    this.restoreSystemBar();
    this.queryAvoidPads();
  }

  aboutToDisappear(): void {
    this.stopDiscovery();
    if (this.darkQuery !== null) {
      this.darkQuery.off('change');
      this.darkQuery = null;
    }
  }

  private refreshLocalIp(): void {
    this.localIp = '...';
    NetInfoService.getInstance().getLocalIp().then((ip: string) => {
      this.localIp = ip;
    });
  }

  private openLive(): void {
    MicLogger.info('openLive');
    this.getUIContext().animateTo({ curve: Motion.enter }, (): void => {
      this.liveOpen = true;
    });
  }

  private closeLive(): void {
    MicLogger.info('closeLive');
    this.getUIContext().animateTo({ curve: Motion.enter }, (): void => {
      this.liveOpen = false;
    });
    this.restoreSystemBar();
  }

  // 直播中配置 sheet 的「前往设置修改」，以同一弹簧收起 Live cover，切到设置 tab（串流继续）。
  private openSettingsFromLive(): void {
    MicLogger.info('live → settings');
    this.getUIContext().animateTo({ curve: Motion.enter }, (): void => {
      this.liveOpen = false;
      this.currentTab = 1;
    });
    this.tabsController.changeIndex(1);
    this.restoreSystemBar();
  }

  private currentDark(): boolean {
    if (this.themeMode === 1) {
      return false;
    }
    if (this.themeMode === 2) {
      return true;
    }
    return this.systemDark;
  }

  private restoreSystemBar(): void {
    UiEnvService.getInstance().setSystemBarLightContent(this.currentDark());
  }

  // 导航材质由 HdsTabs 自适应，主题变化只需恢复系统栏文字颜色。
  private onThemeModeChanged(): void {
    this.restoreSystemBar();
  }

  // 通过读取 materialLevel 建立构建依赖，档位切换后端点弹层下次打开使用最新 Mat.sheet 材质。
  private sheetMaterial(): uiMaterial.ImmersiveMaterial {
    return this.materialLevel >= 0 ? Mat.sheet : Mat.sheet;
  }

  // 状态栏已隐藏，顶部以挖孔避让区、底部以导航/手势避让区为准补偿内边距
  // （顶部防首卡被挖孔遮挡；底部防 dock 贴屏底/内容滚入手势区）。度量统一走 UiEnvService。
  private queryAvoidPads(): void {
    UiEnvService.getInstance().getInsets(this.getUIContext()).then((insets: WindowInsets): void => {
      this.topPad = insets.top;
      this.bottomPad = insets.bottom;
    });
  }

  private async doStart(): Promise<void> {
    if (this.startLock) {
      return;
    }
    this.startLock = true;
    const result = await this.svc.start(this.ipInput, this.portInput);
    this.startLock = false;
    MicLogger.info(`doStart result: ${result}`);
    if (result === StartResult.OK) {
      this.openLive();
    } else {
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

  private buttonLabel(): string {
    if (this.streamBusy === 'running') {
      return '进入串流';
    }
    if (this.streamBusy === 'starting') {
      return '连接中';
    }
    if (this.streamBusy === 'restarting') {
      return '切换中';
    }
    return '连接';
  }

  private buttonSubLabel(): string {
    if (this.streamBusy === 'running') {
      return '串流进行中';
    }
    if (this.streamBusy === 'starting') {
      return '正在连接';
    }
    if (this.streamBusy === 'restarting') {
      return '参数切换中';
    }
    return '开始串流';
  }

  private buttonEnabled(): boolean {
    return this.streamBusy === 'idle' && !this.probing && this.netOnline;
  }

  private onMainButton(): void {
    if (this.streamBusy === 'running') {
      this.openLive();
      return;
    }
    if (this.streamBusy === 'idle' && !this.probing && this.netOnline) {
      this.doStart();
    }
  }

  // 本软件仅内网（LAN/WiFi）连接，DeviceCard 只显示 WiFi 质量与本机 WiFi IP，
  // 蜂窝承载不显示质量与 IP（蜂窝 IP 对内网串流无意义）。
  private wifiIpDisplay(): string {
    if (this.netBearer !== 'wifi') {
      return '未连接 WiFi';
    }
    return this.localIp;
  }

  private wifiIpColor(): ResourceColor {
    return this.netBearer === 'wifi' ? this.accentColor() : $r('app.color.text_hint');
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

  private qualityBgColor(): string {
    if (this.netQuality === 'good') {
      return '#2434C759';
    }
    if (this.netQuality === 'fair') {
      return '#24FF9500';
    }
    return '#24FF6A6A';
  }

  private miniTitle(): string {
    if (this.streamBusy === 'running') {
      return '正在串流';
    }
    if (this.streamBusy === 'starting') {
      return '正在连接';
    }
    return '参数切换中';
  }

  private openSheet(): void {
    this.ipDraft = this.ipInput;
    this.portDraft = this.portInput;
    this.rxKindDraft = this.rxKind;
    this.sheetError = '';
    this.sheetOpen = true;
    this.startDiscovery();
  }

  // 打开端点弹层即启动 mDNS 自动发现（MicYou `_micyou._tcp` / HarmonyMic `_harmonymic._tcp`），
  // 发现结果点选即可回填 IP/端口/接收端类型；关闭弹层自动停止搜索。
  private startDiscovery(): void {
    const ctx = AppStorage.get<common.UIAbilityContext>('abilityContext');
    if (ctx === undefined) {
      return;
    }
    this.nearbyDevices = [];
    this.discovering = true;
    this.discovery.start(ctx, (devices: DiscoveredDevice[], scanning: boolean): void => {
      this.nearbyDevices = devices;
      this.discovering = scanning;
    });
  }

  private stopDiscovery(): void {
    this.discovery.stop();
    this.discovering = false;
  }

  private applyDiscovered(dev: DiscoveredDevice): void {
    this.ipDraft = dev.ip;
    this.portDraft = String(dev.port);
    this.rxKindDraft = dev.kind;
    this.sheetError = '';
  }

  // 接收端类型切换，端口默认值联动（9000↔9123），用户已手改端口则保留。
  private pickRxKind(kind: string): void {
    if (this.rxKindDraft === kind) {
      return;
    }
    if (kind === 'micyou' && this.portDraft === '9000') {
      this.portDraft = '9123';
    } else if (kind === 'harmonymic' && this.portDraft === '9123') {
      this.portDraft = '9000';
    }
    this.rxKindDraft = kind;
    this.sheetError = '';
  }

  private confirmSheet(): void {
    this.svc.updateEndpoint(this.ipDraft, this.portDraft).then((ok: boolean) => {
      if (ok) {
        this.svc.setRxKind(this.rxKindDraft);
        this.stopDiscovery();
        this.sheetOpen = false;
      } else {
        this.sheetError = 'IP 或端口不合法';
      }
    });
  }

  @Builder
  OccupiedBanner() {
    if (this.micOccupied) {
      Row({ space: 10 }) {
        Text('麦克风被其他应用占用')
          .fontSize(13)
          .fontColor($r('app.color.danger'))
          .layoutWeight(1)
        Text('重试')
          .fontSize(13)
          .fontColor($r('app.color.btn_selected_text'))
          .height(40)
          .padding({ left: 14, right: 14 })
          .borderRadius(20)
          .backgroundColor($r('app.color.danger'))
          .onClick(() => {
            this.doStart();
          })
      }
      .width('100%')
      .padding(12)
      .borderRadius(15)
      .border({ width: 1, color: $r('app.color.danger') })
      .backgroundColor($r('app.color.card_bg'))
    }
  }

  @Builder
  OfflineBanner() {
    if (!this.netOnline) {
      Row({ space: 8 }) {
        Text('网络不可用 · 请检查 WiFi 或数据连接')
          .fontSize(12)
          .fontColor($r('app.color.text_warn'))
          .layoutWeight(1)
          .maxLines(1)
      }
      .width('100%')
      .padding(10)
      .borderRadius(12)
      .border({ width: 1, color: '#FF9500' })
    }
  }

  @Builder
  DeviceCard() {
    Row({ space: 12 }) {
      // layered 图标在应用内合成（背景层+前景层，暗色自动取 dark\media\foreground），
      // 复刻启动器应用图标外观。
      Stack() {
        Image($r('app.media.background'))
          .width(44)
          .height(44)
        Image($r('app.media.foreground'))
          .width(44)
          .height(44)
      }
      .width(44)
      .height(44)
      .borderRadius(10)
      .clip(true)
      Column({ space: 2 }) {
        Text('VoxBridge')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text('手机 → PC 网络麦克风')
          .fontSize(12)
          .fontColor($r('app.color.text_subtitle'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Column({ space: 2 }) {
        Text('本机 WiFi IP')
          .fontSize(12)
          .fontColor($r('app.color.text_hint'))
        Text(this.wifiIpDisplay())
          .fontSize(12)
          .fontColor(this.wifiIpColor())
          .maxLines(1)
          .constraintSize({ maxWidth: 120 })
        Row({ space: 6 }) {
          if (this.netBearer === 'wifi') {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.wifi'))
                .fontSize(10)
                .fontColor([$r('app.color.text_secondary')])
              Text('WiFi')
                .fontSize(10)
                .fontColor($r('app.color.text_secondary'))
            }
            .height(17)
            .padding({ left: 8, right: 8 })
            .borderRadius(9)
            .backgroundColor($r('app.color.btn_unselected_bg'))
            Row({ space: 4 }) {
              Circle({ width: 5, height: 5 })
                .fill(this.qualityColor())
              Text(this.qualityLabel())
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.qualityColor())
            }
            .height(17)
            .padding({ left: 8, right: 8 })
            .borderRadius(9)
            .backgroundColor(this.qualityBgColor())
          } else {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.wifi'))
                .fontSize(10)
                .fontColor([$r('app.color.text_hint')])
              Text('WiFi 未连接')
                .fontSize(10)
                .fontColor($r('app.color.text_secondary'))
            }
            .height(17)
            .padding({ left: 8, right: 8 })
            .borderRadius(9)
            .backgroundColor($r('app.color.btn_unselected_bg'))
          }
        }
        .margin({ top: 5 })
      }
      .alignItems(HorizontalAlign.End)
      .padding(8)
      .onClick(() => {
        this.refreshLocalIp();
      })
    }
    .width('100%')
    .padding(14)
    .borderRadius(15)
    .backgroundColor($r('app.color.card_bg'))
    .border({ width: 1, color: $r('app.color.mat_line') })
  }

  // 弹出/收起必须包在 animateTo 内，geometryTransition 边界过渡依赖同一动画批次内的出现/消失。
  private openCfgPop(): void {
    this.getUIContext().animateTo({ curve: Motion.pop }, (): void => {
      this.cfgPopOpen = true;
    });
  }

  private closeCfgPop(): void {
    this.getUIContext().animateTo({ curve: Motion.pop }, (): void => {
      this.cfgPopOpen = false;
    });
  }

  @Builder
  ConfigCard() {
    // 弹出期间入口行卸载（geometryTransition 要求同 id 组件互斥出现），
    // 容器塌陷为零高，下方卡片随 animateTo 弹簧补位上移，收回时挤回原位。
    Column() {
      if (!this.cfgPopOpen) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text('连接配置')
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
            Text('音源 · 参数 · 降噪')
              .fontSize(12)
              .fontColor($r('app.color.text_secondary'))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
          if (this.probing) {
            Text('检测中...')
              .fontSize(12)
              .fontColor($r('app.color.text_warn'))
          }
          Text('›')
            .fontSize(18)
            .fontColor($r('app.color.text_hint'))
            .width(32)
            .height(32)
            .textAlign(TextAlign.Center)
        }
        .width('100%')
        .padding(12)
        .borderRadius(15)
        .backgroundColor($r('app.color.card_bg'))
        .border({ width: 1, color: $r('app.color.mat_line') })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        // 与弹出卡共享几何转场 id，打开时弹出卡从本行边界生长，关闭时缩回原位。
        .geometryTransition('cfgPopGeo')
        .transition(TransitionEffect.OPACITY.animation({ curve: Motion.pop }))
        .onClick(() => {
          this.openCfgPop();
        })
      }
    }
    .width('100%')
  }

  // 弹出式配置卡遮罩，点击空白关闭；与卡体分离为根 Stack 平级子节点，
  // 卡体容器 HitTestMode.Transparent 让空白区命中遮罩、卡内不误关。
  @Builder
  CfgPopDim() {
    Column()
      .width('100%')
      .height('100%')
      .backgroundColor('#66000000')
      .transition(TransitionEffect.OPACITY.animation({ curve: Motion.fold }))
      .onClick(() => {
        this.closeCfgPop();
      })
  }

  @Builder
  CfgPopCard() {
    Column() {
      Column() {
        Row({ space: 8 }) {
          Text('连接配置')
            .fontSize(17)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .layoutWeight(1)
          Text('✕')
            .fontSize(15)
            .fontColor($r('app.color.text_secondary'))
            .width(32)
            .height(32)
            .textAlign(TextAlign.Center)
            .borderRadius(16)
            .backgroundColor($r('app.color.btn_unselected_bg'))
            .onClick(() => {
              this.closeCfgPop();
            })
        }
        .width('100%')
        .height(44)

        ConfigSections({ showEq: false, segmentMode: true, segmentFlat: true })
      }
      .width('100%')
      .padding(14)
      .borderRadius(20)
      .backgroundColor($r('app.color.card_bg'))
      .border({ width: 1, color: $r('app.color.mat_line') })
      // 与入口行共享几何转场 id（互斥出现），卡体从点击位置边界生长/缩回，内容随 OPACITY 交叉淡化。
      .geometryTransition('cfgPopGeo')
      .transition(TransitionEffect.OPACITY.animation({ curve: Motion.pop }))
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 20, right: 20, top: this.topPad + 20, bottom: this.bottomPad + 20 })
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  ConnectButton() {
    Column({ space: 2 }) {
      Text(this.buttonLabel())
        .fontSize(16)
        .fontWeight(FontWeight.Bold)
        .fontColor(Color.White)
      Text(this.buttonSubLabel())
        .fontSize(12)
        .fontColor(Color.White)
        .opacity(0.85)
    }
    .width(96)
    .height(96)
    .borderRadius(48)
    .justifyContent(FlexAlign.Center)
    .backgroundColor(this.accentColor())
    .shadow({
      radius: 26,
      offsetY: 10,
      color: this.accentSoft(0.35)
    })
    .opacity(this.buttonEnabled() ? 1 : 0.45)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
    .onClick(() => {
      this.onMainButton();
    })
  }

  @Builder
  ConnectCard() {
    Column({ space: 14 }) {
      Row({ space: 6 }) {
        Text('目标端点')
          .fontSize(12)
          .fontColor($r('app.color.text_secondary'))
        Blank()
        Text(`${this.ipInput}:${this.portInput}`)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .maxLines(1)
        Text('›')
          .fontSize(16)
          .fontColor($r('app.color.text_hint'))
          .width(32)
          .height(32)
          .textAlign(TextAlign.Center)
      }
      .width('100%')
      .height(44)
      .onClick(() => {
        this.openSheet();
      })
      this.ConnectButton()
      Text(this.statConn)
        .fontSize(12)
        .fontColor($r('app.color.text_hint'))
    }
    .width('100%')
    .padding(16)
    .borderRadius(15)
    .backgroundColor($r('app.color.card_bg'))
    .border({ width: 1, color: $r('app.color.mat_line') })
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  EndpointSheet() {
    Column({ space: 14 }) {
      Text('编辑目标端点')
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      Text('接收端类型')
        .fontSize(12)
        .fontColor($r('app.color.text_hint'))
        .width('100%')
      Row({ space: 8 }) {
        Text('VoxBridge 接收器')
          .fontSize(13)
          .height(40)
          .layoutWeight(1)
          .padding({ left: 6, right: 6 })
          .borderRadius(20)
          .textAlign(TextAlign.Center)
          .maxLines(1)
          .fontColor(this.rxKindDraft === 'harmonymic' ? $r('app.color.btn_selected_text') : $r('app.color.text_primary'))
          .backgroundColor(this.rxKindDraft === 'harmonymic' ? this.accentColor() : $r('app.color.btn_unselected_bg'))
          .onClick(() => {
            this.pickRxKind('harmonymic');
          })
        Text('MicYou 桌面端')
          .fontSize(13)
          .height(40)
          .layoutWeight(1)
          .padding({ left: 6, right: 6 })
          .borderRadius(20)
          .textAlign(TextAlign.Center)
          .maxLines(1)
          .fontColor(this.rxKindDraft === 'micyou' ? $r('app.color.btn_selected_text') : $r('app.color.text_primary'))
          .backgroundColor(this.rxKindDraft === 'micyou' ? this.accentColor() : $r('app.color.btn_unselected_bg'))
          .onClick(() => {
            this.pickRxKind('micyou');
          })
      }
      .width('100%')
      if (this.rxKindDraft === 'micyou') {
        Text('需在电脑安装 MicYou 桌面端（官方 Releases），与本机同一网络，默认端口 9123')
          .fontSize(11)
          .fontColor($r('app.color.text_hint'))
          .width('100%')
      }
      Row() {
        Text('附近的电脑')
          .fontSize(12)
          .fontColor($r('app.color.text_hint'))
        Blank()
        Text('重新搜索')
          .fontSize(12)
          .fontColor(this.accentColor())
          .onClick(() => {
            this.startDiscovery();
          })
      }
      .width('100%')

      if (this.nearbyDevices.length > 0) {
        Column({ space: 8 }) {
          ForEach(this.nearbyDevices, (dev: DiscoveredDevice) => {
            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(dev.name)
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.text_primary'))
                  .maxLines(1)
                Text(`${dev.ip}:${dev.port} · ${dev.kind === 'micyou' ? 'MicYou 桌面端' : 'VoxBridge 接收端'}`)
                  .fontSize(11)
                  .fontColor($r('app.color.text_hint'))
                  .maxLines(1)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
              Text('选择')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.accentColor())
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(12)
            .backgroundColor($r('app.color.btn_unselected_bg'))
            .onClick(() => {
              this.applyDiscovered(dev);
            })
          }, (dev: DiscoveredDevice) => dev.id)
        }
        .width('100%')
      } else {
        Text(this.discovering ? '正在搜索同一 Wi-Fi 下的电脑…' : '暂未发现设备，可点「重新搜索」或手动输入 IP')
          .fontSize(12)
          .fontColor($r('app.color.text_hint'))
          .width('100%')
      }

      TextInput({ placeholder: 'PC 端 IP 地址', text: this.ipDraft })
        .onChange((value: string) => {
          this.ipDraft = value;
          this.sheetError = '';
        })
        .maxLength(15)
        .borderRadius(12)
        .width('100%')
      TextInput({ placeholder: '端口 (1-65535)', text: this.portDraft })
        .onChange((value: string) => {
          this.portDraft = value;
          this.sheetError = '';
        })
        .type(InputType.Number)
        .maxLength(5)
        .borderRadius(12)
        .width('100%')
      if (this.sheetError.length > 0) {
        Text(this.sheetError)
          .fontSize(12)
          .fontColor($r('app.color.danger'))
          .width('100%')
      }
      Row({ space: 12 }) {
        // 统一按钮视觉，次按钮 btn_unselected_bg + text_primary、主按钮 accent + 白字；
        // 使用纯 Text 胶囊（与配置区 Pill / 设置面板一致），避免 Button 默认形状/材质叠加出多余边框。
        Text('取消')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .height(48)
          .borderRadius(15)
          .backgroundColor($r('app.color.btn_unselected_bg'))
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            this.stopDiscovery();
            this.sheetOpen = false;
          })
        Text('保存')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
          .height(48)
          .borderRadius(15)
          .backgroundColor(this.accentColor())
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            this.confirmSheet();
          })
      }
      .width('100%')
    }
    .padding(20)
    .width('100%')
  }

  // HdsTabs 自定义页签项：图标选中态弹簧缩放，颜色使用主题强调色与次级字色。
  @Builder
  TabItem(index: number, label: string, activeIcon: Resource, inactiveIcon: Resource) {
    Column({ space: 3 }) {
      SymbolGlyph(this.currentTab === index ? activeIcon : inactiveIcon)
        .fontSize(25)
        .scale({
          x: this.currentTab === index ? 1.08 : 0.94,
          y: this.currentTab === index ? 1.08 : 0.94
        })
        .animation({ curve: Motion.pop })
        .fontColor([this.currentTab === index ? this.accentColor() : $r('app.color.text_secondary')])
      Text(label)
        .fontSize(10)
        .fontColor(this.currentTab === index ? this.accentColor() : $r('app.color.text_secondary'))
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onClick(() => {
      MicLogger.info(`tab tap: ${index}`);
      this.currentTab = index;
      this.tabsController.changeIndex(index);
    })
  }

  @Builder
  MiniLiveBar() {
    Column() {
      Row({ space: 10 }) {
        SymbolGlyph($r('sys.symbol.waveform'))
          .fontSize(22)
          .fontColor([$r('app.color.live_green')])
        Column({ space: 2 }) {
          Text(this.miniTitle())
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
          Text(this.statRecord)
            .fontSize(12)
            .fontColor($r('app.color.text_hint'))
            .maxLines(1)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        SymbolGlyph($r('sys.symbol.chevron_down'))
          .fontSize(20)
          .fontColor([$r('app.color.text_secondary')])
          .rotate({ angle: 180 })
      }
      .width('100%')
      .height(60)
      .padding({ left: 14, right: 14 })
      .borderRadius(15)
      .backgroundColor($r('app.color.card_bg'))
      .border({ width: 1, color: $r('app.color.mat_line') })
      .transition(
        TransitionEffect.translate({ y: 40 })
          .combine(TransitionEffect.OPACITY)
          .animation({ curve: Motion.settle })
      )
      .id('liveMiniBar')
      // 一镜到底 follow 端，与 LiveView VizCard 的 anchor 端共享 liveCard 几何映射；
      // liveOpen 期间本节点由 build 卸载，保证同一时刻只有 anchor 存在。
      .geometryTransition('liveCard', { follow: true })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
      .onClick(() => {
        this.openLive();
      })
    }
    .width('100%')
    .padding({ left: 20, right: 20, bottom: this.bottomPad + TAB_BAR_H + 16 + 6 })
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  LiveCover() {
    LiveView({
      onExit: (): void => {
        this.closeLive();
      },
      onOpenSettings: (): void => {
        this.openSettingsFromLive();
      }
    })
  }

  // 底部导航：HdsTabs 悬浮样式 + 沉浸材质（IMMERSIVE / ADAPTIVE），
  // 关闭横向滑动避免与设置页滑块、EQ 拖拽手势冲突。
  @Builder
  MainTabs() {
    HdsTabs({ index: this.currentTab, controller: this.tabsController }) {
      TabContent() {
        Scroll() {
          Column({ space: 12 }) {
            this.OfflineBanner()
            this.OccupiedBanner()
            this.DeviceCard()
            this.ConfigCard()
            this.ConnectCard()
          }
          .width('100%')
          .constraintSize({ maxWidth: 500 })
          .padding({ left: 20, right: 20, top: this.topPad + 20, bottom: this.bottomPad + 100 })
        }
        .width('100%')
        .height('100%')
        // 页签切换入场动效，未选中时隐去并偏移，切回时按 Motion.enter 弹簧淡入+滑入（不再是硬切）。
        .opacity(this.currentTab === 0 ? 1 : 0)
        .translate({ x: this.currentTab === 0 ? 0 : -28 })
        .animation({ curve: Motion.enter })
        .align(Alignment.Top)
        .scrollable(ScrollDirection.Vertical)
        .edgeEffect(EdgeEffect.Spring)
        .scrollBar(BarState.Off)
      }
      .tabBar(this.TabItem(0, '连接', $r('sys.symbol.mic_fill'), $r('sys.symbol.mic')))

      TabContent() {
        Column() {
          SettingsView()
        }
        .width('100%')
        .height('100%')
        .opacity(this.currentTab === 1 ? 1 : 0)
        .translate({ x: this.currentTab === 1 ? 0 : 28 })
        .animation({ curve: Motion.enter })
      }
      .tabBar(this.TabItem(1, '设置', $r('sys.symbol.gearshape_fill'), $r('sys.symbol.gearshape')))
    }
    .width('100%')
    .height('100%')
    .barPosition(BarPosition.End)
    .vertical(false)
    .barOverlap(true)
    .scrollable(false)
    .barHeight(TAB_BAR_H)
    .barFloatingStyle({
      barWidth: {
        smallWidth: 200,
        mediumWidth: 240,
        largeWidth: 280
      },
      barSideMargin: 16,
      barBottomMargin: this.bottomPad + 16,
      adaptToHandedness: true,
      systemMaterialEffect: {
        materialType: hdsMaterial.MaterialType.IMMERSIVE,
        materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
      }
    })
    .onChange((index: number) => {
      this.currentTab = index;
    })
    // Live 全屏 cover 挂在导航容器上。
    .bindContentCover($$this.liveOpen, this.LiveCover(), {
      // 共享元素转场要求 cover 的 modalTransition 为 NONE。
      modalTransition: ModalTransition.NONE,
      onWillDismiss: (action: DismissContentCoverAction) => {
        // 返回手势/点遮罩：同一弹簧曲线反向收起，共享元素沿原路径回归 MiniLiveBar。
        this.getUIContext().animateTo({ curve: Motion.enter }, (): void => {
          this.liveOpen = false;
        });
        action.dismiss();
        this.restoreSystemBar();
      },
      // 关闭后仅恢复系统栏文字颜色；状态栏在整个串流页期间保持隐藏。
      onDisappear: () => {
        this.restoreSystemBar();
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      if (this.welcomed === 1) {
        this.MainTabs()
        if (this.streamBusy !== 'idle' && !this.liveOpen) {
          this.MiniLiveBar()
        }
        // 连接配置弹出层与 MiniLiveBar 同级挂载在根 Stack。
        if (this.cfgPopOpen) {
          this.CfgPopDim()
          this.CfgPopCard()
        }
      }
      if (this.welcomed === 0) {
        WelcomeView({ onDone: (): void => {
          this.getUIContext().animateTo({ curve: Motion.enter }, (): void => {
            this.welcomed = 1;
          });
        } })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_bg'))
    .radialGradient({
      center: ['50%', '12%'],
      radius: '80%',
      // 一级主界面与展开后的暗色页共用主题色氛围光，顶部辉光跟随 themeAccent，不再固定蓝灰。
      colors: [[this.accentSoft(0.14), 0], [$r('app.color.page_bg'), 1]]
    })
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
    .bindSheet($$this.sheetOpen, this.EndpointSheet(), {
      height: 640,
      dragBar: true,
      showClose: false,
      // 使用 systemMaterial 时不再叠加 backgroundColor/border/shadow。
      systemMaterial: this.sheetMaterial(),
      onDisappear: () => {
        this.stopDiscovery();
      }
    })
  }
}
