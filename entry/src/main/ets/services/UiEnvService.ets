import { common } from '@kit.AbilityKit';
import { UIContext, window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { MicLogger } from 'common';

// 窗口避让区 / 尺寸快照（vp），全局只保留一份 getLastWindow + avoidAreaChange 监听。
export interface WindowInsets {
  top: number;
  bottom: number;
  left: number;
  right: number;
  width: number;
}

export type InsetsListener = (insets: WindowInsets) => void;

// 窗口环境单例：状态栏内容色、屏幕常亮与避让区度量，供各页面复用。
export class UiEnvService {
  private static instance: UiEnvService | null = null;
  private win: window.Window | null = null;
  private winPromise: Promise<window.Window | null> | null = null;
  private pendingLight: boolean | null = null;
  private ui: UIContext | null = null;
  private listeners: InsetsListener[] = [];
  private cachedInsets: WindowInsets = { top: 0, bottom: 0, left: 0, right: 0, width: 0 };
  private avoidAreaWatched: boolean = false;

  static getInstance(): UiEnvService {
    if (UiEnvService.instance === null) {
      UiEnvService.instance = new UiEnvService();
    }
    return UiEnvService.instance;
  }

  init(context: common.UIAbilityContext): void {
    if (this.winPromise !== null) {
      return;
    }
    this.winPromise = window.getLastWindow(context)
      .then((mainWin: window.Window): window.Window | null => {
        this.win = mainWin;
        const pending = this.pendingLight;
        if (pending !== null) {
          this.pendingLight = null;
          this.setSystemBarLightContent(pending);
        }
        this.hideSystemBar();
        this.watchAvoidArea(mainWin);
        this.measure(mainWin);
        return mainWin;
      })
      .catch((error: BusinessError): window.Window | null => {
        MicLogger.warn(`UiEnvService 获取主窗口失败: ${error.message}`);
        return null;
      });
  }

  // 查询当前窗口避让区（上下左右）与窗口宽度（vp）；用于各页内边距与悬浮 dock 宽度。
  getInsets(ui: UIContext): Promise<WindowInsets> {
    this.ui = ui;
    return this.ensureWindow().then((win: window.Window | null): WindowInsets => {
      if (win === null) {
        return this.cachedInsets;
      }
      return this.measure(win);
    });
  }

  cached(): WindowInsets {
    return this.cachedInsets;
  }

  addInsetsListener(listener: InsetsListener): void {
    if (this.listeners.indexOf(listener) >= 0) {
      return;
    }
    this.listeners.push(listener);
    if (this.win !== null) {
      this.watchAvoidArea(this.win);
    }
  }

  removeInsetsListener(listener: InsetsListener): void {
    const idx = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }

  private ensureWindow(): Promise<window.Window | null> {
    if (this.winPromise !== null) {
      return this.winPromise;
    }
    return Promise.resolve(this.win);
  }

  private watchAvoidArea(win: window.Window): void {
    if (this.avoidAreaWatched) {
      return;
    }
    this.avoidAreaWatched = true;
    try {
      win.on('avoidAreaChange', (): void => {
        const insets = this.measure(win);
        for (let i = 0; i < this.listeners.length; i++) {
          this.listeners[i](insets);
        }
      });
    } catch (error) {
      const err = error as BusinessError;
      MicLogger.warn(`UiEnvService 避让区监听注册失败: ${err.message}`);
    }
  }

  private measure(win: window.Window): WindowInsets {
    const ui = this.ui;
    if (ui === null) {
      return this.cachedInsets;
    }
    try {
      const sys = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const cut = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
      const top = Math.max(ui.px2vp(sys.topRect.height), ui.px2vp(cut.topRect.height));
      const bottom = Math.max(ui.px2vp(sys.bottomRect.height), ui.px2vp(cut.bottomRect.height));
      const left = Math.max(ui.px2vp(sys.leftRect.width), ui.px2vp(cut.leftRect.width));
      const right = Math.max(ui.px2vp(sys.rightRect.width), ui.px2vp(cut.rightRect.width));
      const width = ui.px2vp(win.getWindowProperties().windowRect.width);
      this.cachedInsets = {
        top: top,
        bottom: bottom,
        left: left,
        right: right,
        width: width
      };
    } catch (error) {
      const err = error as BusinessError;
      MicLogger.warn(`UiEnvService 避让区读取失败: ${err.message}`);
    }
    return this.cachedInsets;
  }

  async setSystemBarLightContent(light: boolean): Promise<void> {
    const win = this.win;
    if (win === null) {
      this.pendingLight = light;
      return;
    }
    const color = light ? '#FFFFFF' : '#000000';
    try {
      await win.setWindowSystemBarProperties({
        statusBarContentColor: color,
        navigationBarContentColor: color
      });
    } catch (error) {
      const err = error as BusinessError;
      MicLogger.warn(`UiEnvService 状态栏设置失败: ${err.message}`);
    }
  }

  async setKeepScreenOn(on: boolean): Promise<void> {
    const win = this.win;
    if (win === null) {
      return;
    }
    try {
      await win.setWindowKeepScreenOn(on);
    } catch (error) {
      const err = error as BusinessError;
      MicLogger.warn(`UiEnvService 屏幕常亮设置失败: ${err.message}`);
    }
  }

  // 隐藏状态栏实现全屏沉浸（保留底部导航栏）；顶部内容区可完整展示与交互。
  async hideSystemBar(): Promise<void> {
    const win = this.win;
    if (win === null) {
      return;
    }
    try {
      await win.setWindowSystemBarEnable(['navigation']);
      MicLogger.info('状态栏已隐藏（沉浸模式）');
    } catch (error) {
      const err = error as BusinessError;
      MicLogger.warn(`UiEnvService 状态栏隐藏失败: ${err.message}`);
    }
  }
}
