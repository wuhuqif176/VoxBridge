import { bundleManager } from '@kit.AbilityKit';
import { audio } from '@kit.AudioKit';
import { ThemeService, AccentPreset } from 'common';
import { StreamService } from '../services/StreamService';
import { UiEnvService, InsetsListener, WindowInsets } from '../services/UiEnvService';
import { ConfigSections } from '../component/ConfigSections';
import { SettingGroup } from '../component/SettingGroup';
import { MotionTuner } from '../component/MotionTuner';

// 设置页六组分层：音频 / 串流与后台 / 设备 / 外观 / 动效 / 系统，默认只展开「音频」。
// 音频配置复用 ConfigSections。
@Component
export struct SettingsView {
  @StorageProp('themeAccent') accentHex: string = '#007AFF';
  @StorageProp('themeAccentRgb') accentRgb: string = '0,122,255';
  @StorageProp('themeAccentId') accentId: string = 'blue';
  @StorageProp('cfgAnimIntensity') animIntensity: number = 0.5;
  @StorageProp('cfgAnimSpeed') animSpeed: number = 1;
  @StorageProp('animRevision') animRevision: number = 0;

  private accentColor(): string {
    return this.accentHex;
  }

  private accentSoft(alpha: number): string {
    return `rgba(${this.accentRgb},${alpha})`;
  }

  @StorageProp('probeText') probeText: string = '能力未探测';
  @StorageProp('probing') probing: boolean = false;
  @StorageProp('statLog') logText: string = '';
  @StorageProp('cfgKeepScreenOn') keepScreenOn: boolean = false;
  @StorageProp('cfgAutoRecover') autoRecover: boolean = true;
  @StorageProp('cfgAutoDowngrade') autoDowngrade: boolean = true;
  @State themeMode: number = 0;
  @State appVersion: string = '1.1';
  @State deviceList: audio.AudioDeviceDescriptors = [];
  @State selectedDeviceId: number = -1;
  @State expandAudio: boolean = true;
  @State expandStreaming: boolean = false;
  @State expandDevice: boolean = false;
  @State expandAppearance: boolean = false;
  @State expandMotion: boolean = false;
  @State expandSystem: boolean = false;
  @StorageProp('cfgMaterialLevel') materialLevel: number = 1;
  @State topPad: number = 0;
  @State bottomPad: number = 0;
  private svc: StreamService = StreamService.getInstance();
  private insetsListener: InsetsListener = (insets: WindowInsets): void => {
    this.topPad = insets.top;
    this.bottomPad = insets.bottom;
  };

  aboutToAppear(): void {
    this.themeMode = ThemeService.getInstance().getMode();
    this.loadVersion();
    this.refreshDevices();
    const env = UiEnvService.getInstance();
    env.getInsets(this.getUIContext()).then((insets: WindowInsets): void => {
      this.topPad = insets.top;
      this.bottomPad = insets.bottom;
    });
    env.addInsetsListener(this.insetsListener);
  }

  aboutToDisappear(): void {
    UiEnvService.getInstance().removeInsetsListener(this.insetsListener);
  }

  private loadVersion(): void {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      if (info.versionName.length > 0) {
        this.appVersion = info.versionName;
      }
    } catch (error) {
      // 读取版本号失败时保留默认值
    }
  }

  // 直接翻转展开状态，折叠高度动画由 SettingGroup 内部 onExpandedChanged 的 animateTo 驱动，
  // 折叠高度动画由 SettingGroup 内部驱动。
  private toggleGroup(which: number): void {
    if (which === 0) {
      this.expandAudio = !this.expandAudio;
    } else if (which === 1) {
      this.expandStreaming = !this.expandStreaming;
    } else if (which === 2) {
      this.expandDevice = !this.expandDevice;
    } else if (which === 3) {
      this.expandAppearance = !this.expandAppearance;
    } else if (which === 4) {
      this.expandMotion = !this.expandMotion;
    } else {
      this.expandSystem = !this.expandSystem;
    }
  }

  private pickTheme(mode: number): void {
    if (this.themeMode === mode) {
      return;
    }
    this.themeMode = mode;
    ThemeService.getInstance().setMode(mode);
  }

  private pickMaterialLevel(level: number): void {
    if (this.materialLevel === level) {
      return;
    }
    this.svc.setMaterialLevel(level);
  }

  private matLevelLabel(): string {
    if (this.materialLevel === 0) {
      return '柔和';
    }
    if (this.materialLevel === 2) {
      return '浓郁';
    }
    return '标准';
  }

  private appearanceSummary(): string {
    return `${this.themeLabel()} · ${this.accentName()} · 光感${this.matLevelLabel()}`;
  }

  private accentName(): string {
    const presets = ThemeService.presets();
    for (let i = 0; i < presets.length; i++) {
      if (presets[i].id === this.accentId) {
        return presets[i].name;
      }
    }
    return '极光蓝';
  }

  private motionSummary(): string {
    return `强度 ${Math.round(this.animIntensity * 100)}% · 速度 ${this.animSpeed.toFixed(2)}×`;
  }

  private refreshDevices(): void {
    this.deviceList = this.svc.getInputDevices();
    const selected = this.svc.getSelectedInputDevice();
    if (selected !== null) {
      this.selectedDeviceId = selected.id;
    } else {
      this.selectedDeviceId = this.defaultMicDeviceId();
    }
  }

  private defaultMicDeviceId(): number {
    for (let i = 0; i < this.deviceList.length; i++) {
      if (this.deviceList[i].deviceType === audio.DeviceType.MIC) {
        return this.deviceList[i].id;
      }
    }
    return -1;
  }

  private themeLabel(): string {
    if (this.themeMode === 1) {
      return '浅色';
    }
    if (this.themeMode === 2) {
      return '深色';
    }
    return '跟随系统';
  }

  private audioSummary(): string {
    return '音源 · 参数 · 降噪 · 增益与 EQ';
  }

  private streamingSummary(): string {
    return `常亮${this.keepScreenOn ? '开' : '关'} · 恢复${this.autoRecover ? '开' : '关'} · 降级${this.autoDowngrade ? '开' : '关'}`;
  }

  private selectedDeviceLabel(): string {
    for (let i = 0; i < this.deviceList.length; i++) {
      if (this.deviceList[i].id === this.selectedDeviceId) {
        return StreamService.inputDeviceLabel(this.deviceList[i]);
      }
    }
    return '手机麦克风';
  }

  private deviceRowSub(device: audio.AudioDeviceDescriptor): string {
    const base = StreamService.deviceTypeText(device.deviceType);
    return this.selectedDeviceId === device.id ? `${base} · 当前使用` : base;
  }

  private systemSummary(): string {
    return `${this.probeText} · v${this.appVersion}`;
  }

  private pickDevice(device: audio.AudioDeviceDescriptor): void {
    if (this.selectedDeviceId === device.id) {
      return;
    }
    this.selectedDeviceId = device.id;
    this.svc.selectInputDevice(device).then(() => {
      this.refreshDevices();
    });
  }

  // @Builder 直接读取 this 状态保证选中态刷新，参数只传常量。

  @Builder
  ThemeRow(mode: number, label: string, subLabel: string) {
    Row({ space: 12 }) {
      Column({ space: 2 }) {
        Text(label)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text(subLabel)
          .fontSize(12)
          .fontColor($r('app.color.text_hint'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      if (this.themeMode === mode) {
        Circle({ width: 20, height: 20 })
          .fill(this.accentColor())
      } else {
        Circle({ width: 20, height: 20 })
          .fill(Color.Transparent)
          .stroke($r('app.color.text_hint'))
          .strokeWidth(1.5)
      }
    }
    .width('100%')
    .height(50)
    .padding({ left: 10, right: 10 })
    .borderRadius(10)
    .backgroundColor(this.themeMode === mode ? this.accentSoft(0.10) : Color.Transparent)
    .onClick(() => {
      this.pickTheme(mode);
    })
  }

  @Builder
  MaterialRow(level: number, label: string, subLabel: string) {
    Row({ space: 12 }) {
      Column({ space: 2 }) {
        Text(label)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text(subLabel)
          .fontSize(12)
          .fontColor($r('app.color.text_hint'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      if (this.materialLevel === level) {
        Circle({ width: 20, height: 20 })
          .fill(this.accentColor())
      } else {
        Circle({ width: 20, height: 20 })
          .fill(Color.Transparent)
          .stroke($r('app.color.text_hint'))
          .strokeWidth(1.5)
      }
    }
    .width('100%')
    .height(50)
    .padding({ left: 10, right: 10 })
    .borderRadius(10)
    .backgroundColor(this.materialLevel === level ? this.accentSoft(0.10) : Color.Transparent)
    .onClick(() => {
      this.pickMaterialLevel(level);
    })
  }

  @Builder
  AccentChip(preset: AccentPreset) {
    Column({ space: 4 }) {
      Stack() {
        Circle({ width: 28, height: 28 })
          .fill(preset.hex)
        if (this.accentId === preset.id) {
          Text('✓')
            .fontSize(13)
            .fontWeight(FontWeight.Bold)
            .fontColor(Color.White)
        }
      }
      .width(28)
      .height(28)
      Text(preset.name)
        .fontSize(10)
        .fontColor(this.accentId === preset.id ? this.accentColor() : $r('app.color.text_hint'))
        .maxLines(1)
    }
    .width(48)
    .height(52)
    .justifyContent(FlexAlign.Center)
    .borderRadius(10)
    .backgroundColor(this.accentId === preset.id ? this.accentSoft(0.10) : Color.Transparent)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
    .onClick(() => {
      ThemeService.getInstance().setAccentPreset(preset.id);
    })
  }

  @Builder
  AppearanceContent() {
    Column({ space: 4 }) {
      Text('主题色')
        .fontSize(12)
        .fontColor($r('app.color.text_hint'))
        .width('100%')
        .padding({ left: 10, top: 2 })
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(ThemeService.presets(), (preset: AccentPreset) => {
          this.AccentChip(preset)
        }, (preset: AccentPreset) => preset.id)
      }
      .width('100%')
      .padding({ left: 6, right: 6, bottom: 4 })
      Divider()
        .color($r('app.color.divider'))
        .margin({ top: 2, bottom: 2 })
      Text('显示模式')
        .fontSize(12)
        .fontColor($r('app.color.text_hint'))
        .width('100%')
        .padding({ left: 10 })
      this.ThemeRow(0, '跟随系统', '自动匹配系统深浅色')
      this.ThemeRow(1, '浅色', '始终使用浅色主题')
      this.ThemeRow(2, '深色', '始终使用深色主题')
      Divider()
        .color($r('app.color.divider'))
        .margin({ top: 6, bottom: 6 })
      Text('弹层与提示材质')
        .fontSize(12)
        .fontColor($r('app.color.text_hint'))
        .width('100%')
        .padding({ left: 10 })
      Text('仅改变半模态弹层（端点编辑等）与 Toast 提示的沉浸光感厚度；普通卡片为实色，不受影响。')
        .fontSize(11)
        .fontColor($r('app.color.text_hint'))
        .width('100%')
        .padding({ left: 10, right: 10, bottom: 2 })
      this.MaterialRow(0, '柔和', '弹层 / Toast 材质更薄')
      this.MaterialRow(1, '标准', '默认沉浸光感强度')
      this.MaterialRow(2, '浓郁', '弹层 / Toast 材质更厚')
    }
    .width('100%')
  }

  @Builder
  StreamKeepRow() {
    Row() {
      Text('屏幕常亮')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.keepScreenOn })
        .selectedColor(this.accentColor())
        .onChange((isOn: boolean) => {
          this.svc.setCfgKeepScreenOn(isOn);
        })
    }
    .width('100%')
    .height(50)
    .padding({ left: 10, right: 10 })
  }

  @Builder
  StreamRecoverRow() {
    Row() {
      Text('来电自动恢复')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.autoRecover })
        .selectedColor(this.accentColor())
        .onChange((isOn: boolean) => {
          this.svc.setCfgAutoRecover(isOn);
        })
    }
    .width('100%')
    .height(50)
    .padding({ left: 10, right: 10 })
  }

  @Builder
  StreamDowngradeRow() {
    Row() {
      Text('弱网自动降级')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.autoDowngrade })
        .selectedColor(this.accentColor())
        .onChange((isOn: boolean) => {
          this.svc.setCfgAutoDowngrade(isOn);
        })
    }
    .width('100%')
    .height(50)
    .padding({ left: 10, right: 10 })
  }

  @Builder
  StreamingContent() {
    Column({ space: 4 }) {
      this.StreamKeepRow()
      this.StreamRecoverRow()
      this.StreamDowngradeRow()
    }
    .width('100%')
  }

  @Builder
  DeviceRow(device: audio.AudioDeviceDescriptor) {
    Row({ space: 12 }) {
      Column({ space: 2 }) {
        Text(StreamService.inputDeviceLabel(device))
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text(this.deviceRowSub(device))
          .fontSize(12)
          .fontColor($r('app.color.text_hint'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      if (this.selectedDeviceId === device.id) {
        Circle({ width: 20, height: 20 })
          .fill(this.accentColor())
      } else {
        Circle({ width: 20, height: 20 })
          .fill(Color.Transparent)
          .stroke($r('app.color.text_hint'))
          .strokeWidth(1.5)
      }
    }
    .width('100%')
    .height(50)
    .padding({ left: 10, right: 10 })
    .borderRadius(10)
    .backgroundColor(this.selectedDeviceId === device.id ? this.accentSoft(0.10) : Color.Transparent)
    .onClick(() => {
      this.pickDevice(device);
    })
  }

  @Builder
  FallbackDeviceRow() {
    Row({ space: 12 }) {
      Column({ space: 2 }) {
        Text('手机麦克风')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.text_primary'))
        Text('内置 · 当前使用')
          .fontSize(12)
          .fontColor($r('app.color.text_hint'))
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      Circle({ width: 20, height: 20 })
        .fill(this.accentColor())
    }
    .width('100%')
    .height(50)
    .padding({ left: 10, right: 10 })
    .borderRadius(10)
    .backgroundColor(this.accentSoft(0.10))
  }

  @Builder
  DeviceContent() {
    Column({ space: 4 }) {
      if (this.deviceList.length === 0) {
        this.FallbackDeviceRow()
      } else {
        ForEach(this.deviceList, (device: audio.AudioDeviceDescriptor) => {
          this.DeviceRow(device)
        }, (device: audio.AudioDeviceDescriptor) => `${device.id}`)
      }
      Text('列表来自 AudioSessionManager · 选择后经 selectMediaInputDevice 生效')
        .fontSize(12)
        .fontColor($r('app.color.text_hint'))
        .width('100%')
        .margin({ top: 2 })
    }
    .width('100%')
  }

  @Builder
  DiagnosticsAndAboutContent() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text('重新探测')
          .fontSize(13)
          .fontColor(this.accentColor())
          .height(40)
          .padding({ left: 14, right: 14 })
          .borderRadius(20)
          .backgroundColor($r('app.color.btn_unselected_bg'))
          .opacity(this.probing ? 0.35 : 1)
          .onClick(() => {
            if (!this.probing) {
              this.svc.probeNow();
            }
          })
        Text(this.probeText)
          .fontSize(12)
          .fontColor(this.probing ? $r('app.color.text_warn') : $r('app.color.text_secondary'))
          .layoutWeight(1)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Text('运行日志')
        .fontSize(12)
        .fontColor($r('app.color.text_secondary'))
        .width('100%')
        .margin({ top: 4 })

      Scroll() {
        Column() {
          Text(this.logText.length > 0 ? this.logText : '暂无日志')
            .fontSize(12)
            .fontColor($r('app.color.text_primary'))
            .fontFamily('monospace')
            .textAlign(TextAlign.Start)
            .width('100%')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
      .height(120)
      .width('100%')
      .backgroundColor($r('app.color.log_bg'))
      .borderRadius(10)
      .padding(8)
      .scrollable(ScrollDirection.Vertical)
      .nestedScroll({
        scrollForward: NestedScrollMode.SELF_FIRST,
        scrollBackward: NestedScrollMode.SELF_FIRST
      })

      Divider()
        .color($r('app.color.divider'))
        .margin({ top: 4, bottom: 4 })

      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(`VoxBridge v${this.appVersion}`)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
          Text('手机 → PC 网络麦克风 · PCM over TCP · DeepFilterNet3 端侧降噪')
            .fontSize(12)
            .fontColor($r('app.color.text_hint'))
            .maxLines(2)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({ left: 6, right: 6, top: 2, bottom: 2 })
    }
    .width('100%')
  }

  @Builder
  AudioContent() {
    Column() {
      ConfigSections({ showEq: true, segmentMode: false, forceDark: false, animRev: this.animRevision })
    }
    .width('100%')
    .padding({ left: 2, right: 2, bottom: 2 })
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        // 默认只展开「音频」；其余组折叠，降低首屏认知负担。
        SettingGroup({
          title: '音频',
          summary: this.audioSummary(),
          expanded: this.expandAudio,
          animRev: this.animRevision,
          onToggle: (): void => {
            this.toggleGroup(0);
          }
        }) {
          this.AudioContent()
        }

        SettingGroup({
          title: '串流与后台',
          summary: this.streamingSummary(),
          expanded: this.expandStreaming,
          animRev: this.animRevision,
          onToggle: (): void => {
            this.toggleGroup(1);
          }
        }) {
          this.StreamingContent()
        }

        SettingGroup({
          title: '设备',
          summary: `当前 · ${this.selectedDeviceLabel()}`,
          expanded: this.expandDevice,
          animRev: this.animRevision,
          onToggle: (): void => {
            this.toggleGroup(2);
          }
        }) {
          this.DeviceContent()
        }

        SettingGroup({
          title: '外观',
          summary: this.appearanceSummary(),
          expanded: this.expandAppearance,
          animRev: this.animRevision,
          onToggle: (): void => {
            this.toggleGroup(3);
          }
        }) {
          this.AppearanceContent()
        }

        SettingGroup({
          title: '动效',
          summary: this.motionSummary(),
          expanded: this.expandMotion,
          animRev: this.animRevision,
          onToggle: (): void => {
            this.toggleGroup(4);
          }
        }) {
          MotionTuner()
        }

        SettingGroup({
          title: '系统',
          summary: this.systemSummary(),
          expanded: this.expandSystem,
          animRev: this.animRevision,
          onToggle: (): void => {
            this.toggleGroup(5);
          }
        }) {
          this.DiagnosticsAndAboutContent()
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: 500 })
      .padding({ left: 20, right: 20, top: this.topPad + 20, bottom: this.bottomPad + 100 })
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .edgeEffect(EdgeEffect.Spring)
    .scrollBar(BarState.Off)
  }
}
