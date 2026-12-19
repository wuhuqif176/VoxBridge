import { curves } from '@kit.ArkUI';

// 全项目统一非线性动效 token（springMotion），替换固定时长 / Curve.Friction / EaseInOut / 线性曲线。
// 口径: enter=页面与 cover 进出；fold=折叠展开与箭头；pop=弹层 / 开关 / 选中 / 分段滑块；settle=吸附 / 回弹 / 拖拽归位。
// 可调: intensity∈[0,1] 动画强度（越大阻尼越低、回弹越明显）；speed∈[0.5,1.5] 动画速度（越大 response 越小、到达越快）。
// 约束: 同一交互只用一条曲线；TransitionEffect 与 animateTo 引用同一 token，保证展开/收起对称。
export interface SpringTuning {
  response: number;
  damping: number;
}

export class Motion {
  static intensity: number = 0.5;
  static speed: number = 1.0;
  static enter: curves.ICurve = curves.springMotion(0.42, 0.88);
  static fold: curves.ICurve = curves.springMotion(0.40, 0.90);
  static pop: curves.ICurve = curves.springMotion(0.35, 0.85);
  static settle: curves.ICurve = curves.springMotion(0.60, 0.85);

  private static clamp(value: number, lo: number, hi: number): number {
    if (value < lo) {
      return lo;
    }
    if (value > hi) {
      return hi;
    }
    return value;
  }

  // 由「基础 response / damping + 强度 + 速度」推导实际传给 springMotion 的参数，
  // 预览曲线与真实动画共用同一组参数，拖动滑块即可看到曲线与运动同时变化。
  static spec(baseResponse: number, baseDamping: number, intensity: number, speed: number): SpringTuning {
    const clampedIntensity = Motion.clamp(intensity, 0, 1);
    const clampedSpeed = Motion.clamp(speed, 0.5, 1.5);
    const damping = Motion.clamp(baseDamping * (1.12 - 0.30 * clampedIntensity), 0.5, 1.0);
    const response = Motion.clamp(baseResponse / clampedSpeed, 0.16, 1.0);
    return { response: response, damping: damping };
  }

  static apply(intensity: number, speed: number): void {
    Motion.intensity = Motion.clamp(intensity, 0, 1);
    Motion.speed = Motion.clamp(speed, 0.5, 1.5);
    const e = Motion.spec(0.42, 0.88, Motion.intensity, Motion.speed);
    const f = Motion.spec(0.40, 0.90, Motion.intensity, Motion.speed);
    const p = Motion.spec(0.35, 0.85, Motion.intensity, Motion.speed);
    const s = Motion.spec(0.60, 0.85, Motion.intensity, Motion.speed);
    Motion.enter = curves.springMotion(e.response, e.damping);
    Motion.fold = curves.springMotion(f.response, f.damping);
    Motion.pop = curves.springMotion(p.response, p.damping);
    Motion.settle = curves.springMotion(s.response, s.damping);
  }

  // enter 曲线当前真实参数（动效调校面板绘制曲线与回显数值用）。
  static enterSpec(): SpringTuning {
    return Motion.spec(0.42, 0.88, Motion.intensity, Motion.speed);
  }

  static foldSpec(): SpringTuning {
    return Motion.spec(0.40, 0.90, Motion.intensity, Motion.speed);
  }
}
