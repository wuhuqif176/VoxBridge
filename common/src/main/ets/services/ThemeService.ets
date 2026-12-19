import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { ThemeControl, CustomTheme, CustomColors } from '@kit.ArkUI';
import { MicLogger } from '../utils/Logger';

const PREF_NAME = 'harmonymic_settings';
const KEY_THEME_MODE = 'theme_mode';
const KEY_ACCENT_ID = 'theme_accent';
const DEFAULT_ACCENT_ID = 'blue';
const DEFAULT_ACCENT_HEX = '#007AFF';
const DEFAULT_ACCENT_RGB = '0,122,255';

export interface AccentPreset {
  id: string;
  name: string;
  hex: string;
  rgb: string;
}

// 主题色：brand 作为系统强调色 token，同时把应用自绘强调色（themeAccent / themeAccentRgb）同步到 AppStorage。
class AccentColors implements CustomColors {
  brand: ResourceColor = DEFAULT_ACCENT_HEX;
}

// 主题色预设（浅深色共用一套强调色，确保按钮白字对比度在两种模式下都可读）。
const ACCENT_PRESETS: AccentPreset[] = [
  { id: 'blue', name: '极光蓝', hex: '#007AFF', rgb: '0,122,255' },
  { id: 'violet', name: '星云紫', hex: '#6C5CE7', rgb: '108,92,231' },
  { id: 'mint', name: '薄荷青', hex: '#0E9F8A', rgb: '14,159,138' },
  { id: 'amber', name: '落日橙', hex: '#D96A1C', rgb: '217,106,28' },
  { id: 'rose', name: '樱粉', hex: '#D6408F', rgb: '214,64,143' }
];

export class ThemeService {
  private static instance: ThemeService | null = null;
  private appContext: common.ApplicationContext | null = null;
  private prefStore: preferences.Preferences | null = null;
  private mode: number = 0;
  private accentId: string = DEFAULT_ACCENT_ID;
  private accentHex: string = DEFAULT_ACCENT_HEX;
  private accentRgb: string = DEFAULT_ACCENT_RGB;
  onModeChanged: ((mode: number) => void) | null = null;
  onAccentChanged: ((hex: string, rgb: string, id: string) => void) | null = null;

  static getInstance(): ThemeService {
    if (ThemeService.instance === null) {
      ThemeService.instance = new ThemeService();
    }
    return ThemeService.instance;
  }

  static presets(): AccentPreset[] {
    return ACCENT_PRESETS;
  }

  getMode(): number {
    return this.mode;
  }

  getAccentId(): string {
    return this.accentId;
  }

  getAccentHex(): string {
    return this.accentHex;
  }

  getAccentRgb(): string {
    return this.accentRgb;
  }

  init(context: common.UIAbilityContext): void {
    this.appContext = context.getApplicationContext();
    this.applyBrandTheme();
    this.loadPersisted();
  }

  async setMode(mode: number): Promise<void> {
    if (mode < 0 || mode > 2) {
      return;
    }
    this.mode = mode;
    this.applyColorMode();
    this.notifyModeChanged();
    await this.persistNumber(KEY_THEME_MODE, mode);
  }

  // 切换主题色预设：更新应用强调色与 CustomTheme.brand 并持久化。
  async setAccentPreset(id: string): Promise<void> {
    if (id === this.accentId) {
      return;
    }
    const preset = this.findAccent(id);
    if (preset === null) {
      return;
    }
    this.setAccentState(preset);
    this.applyBrandTheme();
    this.notifyAccentChanged();
    await this.persistString(KEY_ACCENT_ID, id);
    MicLogger.info(`主题色已切换: ${preset.name}`);
  }

  private findAccent(id: string): AccentPreset | null {
    for (let i = 0; i < ACCENT_PRESETS.length; i++) {
      if (ACCENT_PRESETS[i].id === id) {
        return ACCENT_PRESETS[i];
      }
    }
    return null;
  }

  private setAccentState(preset: AccentPreset): void {
    this.accentId = preset.id;
    this.accentHex = preset.hex;
    this.accentRgb = preset.rgb;
  }

  private loadPersisted(): void {
    const appContext = this.appContext;
    if (appContext === null) {
      return;
    }
    preferences.getPreferences(appContext, PREF_NAME).then((store: preferences.Preferences) => {
      this.prefStore = store;
      const stored = store.getSync(KEY_THEME_MODE, 0);
      this.mode = typeof stored === 'number' ? stored : 0;
      this.applyColorMode();
      this.notifyModeChanged();
      MicLogger.info(`主题模式已载入: ${this.themeModeName(this.mode)}`);
      const storedAccent = store.getSync(KEY_ACCENT_ID, DEFAULT_ACCENT_ID);
      const accentId = typeof storedAccent === 'string' ? storedAccent : DEFAULT_ACCENT_ID;
      const storedPreset = this.findAccent(accentId);
      const fallback = this.findAccent(DEFAULT_ACCENT_ID);
      if (storedPreset !== null) {
        this.setAccentState(storedPreset);
      } else if (fallback !== null) {
        this.setAccentState(fallback);
      }
      this.applyBrandTheme();
      this.notifyAccentChanged();
    }).catch((error: BusinessError) => {
      MicLogger.warn(`读取主题设置失败: ${error.message}`);
    });
  }

  private async persistNumber(key: string, value: number): Promise<void> {
    const store = this.prefStore;
    if (store === null) {
      return;
    }
    try {
      store.putSync(key, value);
      await store.flush();
      MicLogger.info(`主题设置已保存: ${key}=${value}`);
    } catch (error) {
      const err = error as BusinessError;
      MicLogger.warn(`保存主题设置失败: ${err.message}`);
    }
  }

  private async persistString(key: string, value: string): Promise<void> {
    const store = this.prefStore;
    if (store === null) {
      return;
    }
    try {
      store.putSync(key, value);
      await store.flush();
    } catch (error) {
      const err = error as BusinessError;
      MicLogger.warn(`保存主题设置失败: ${err.message}`);
    }
  }

  private applyColorMode(): void {
    const appContext = this.appContext;
    if (appContext === null) {
      return;
    }
    try {
      if (this.mode === 1) {
        appContext.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
      } else if (this.mode === 2) {
        appContext.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      } else {
        appContext.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
      }
    } catch (error) {
      const err = error as BusinessError;
      MicLogger.warn(`设置颜色模式失败: ${err.message}`);
    }
  }

  private notifyModeChanged(): void {
    const cb = this.onModeChanged;
    if (cb !== null) {
      cb(this.mode);
    }
  }

  private notifyAccentChanged(): void {
    const cb = this.onAccentChanged;
    if (cb !== null) {
      cb(this.accentHex, this.accentRgb, this.accentId);
    }
  }

  // 通过 ThemeControl.setDefaultTheme 设置系统强调色 brand。
  private applyBrandTheme(): void {
    try {
      const colors = new AccentColors();
      colors.brand = this.accentHex;
      const theme: CustomTheme = { colors: colors };
      ThemeControl.setDefaultTheme(theme);
    } catch (error) {
      const err = error as BusinessError;
      MicLogger.warn(`设置自定义主题失败: ${err.message}`);
    }
  }

  private themeModeName(mode: number): string {
    if (mode === 1) {
      return '浅色';
    }
    if (mode === 2) {
      return '深色';
    }
    return '跟随系统';
  }
}
