import { uiMaterial } from '@kit.ArkUI';

// 沉浸光感材质：仅用于底部悬浮页签、半模态弹层（bindSheet）与 Toast。
// 普通卡片与按钮采用实色表面，不与 backgroundBlurStyle 叠加，减少无效绘制与额外功耗。
// 材质实例全局复用，档位切换时由 applyLevel 重建（柔和 / 标准 / 浓郁）。
export class Mat {
  static sheet: uiMaterial.ImmersiveMaterial =
    new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.REGULAR });
  static toast: uiMaterial.ImmersiveMaterial =
    new uiMaterial.ImmersiveMaterial({ style: uiMaterial.ImmersiveStyle.THIN });

  private static level: number = 1;

  private static sheetStyle(level: number): uiMaterial.ImmersiveStyle {
    if (level === 0) {
      return uiMaterial.ImmersiveStyle.THIN;
    }
    if (level === 2) {
      return uiMaterial.ImmersiveStyle.ULTRA_THICK;
    }
    return uiMaterial.ImmersiveStyle.REGULAR;
  }

  private static toastStyle(level: number): uiMaterial.ImmersiveStyle {
    if (level === 0) {
      return uiMaterial.ImmersiveStyle.ULTRA_THIN;
    }
    if (level === 1) {
      return uiMaterial.ImmersiveStyle.THIN;
    }
    return uiMaterial.ImmersiveStyle.REGULAR;
  }

  static applyLevel(level: number): void {
    const clamped = Math.max(0, Math.min(2, Math.round(level)));
    Mat.level = clamped;
    Mat.sheet = new uiMaterial.ImmersiveMaterial({ style: Mat.sheetStyle(clamped) });
    Mat.toast = new uiMaterial.ImmersiveMaterial({ style: Mat.toastStyle(clamped) });
  }
}
