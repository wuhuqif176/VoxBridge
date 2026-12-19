/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { ThemeService } from 'common';
import { StreamService } from '../services/StreamService';
import { UiEnvService } from '../services/UiEnvService';

const DOMAIN = 0x0206;
const TAG = 'HarmonyMic';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }
    AppStorage.setOrCreate('abilityContext', this.context);
    AppStorage.setOrCreate('themeMode', 0);
    // 主题色：自绘强调色写入 AppStorage，系统 brand 通过 ThemeControl 设置。
    AppStorage.setOrCreate('themeAccent', '#007AFF');
    AppStorage.setOrCreate('themeAccentRgb', '0,122,255');
    AppStorage.setOrCreate('themeAccentId', 'blue');
    ThemeService.getInstance().onModeChanged = (mode: number): void => {
      AppStorage.setOrCreate('themeMode', mode);
    };
    ThemeService.getInstance().onAccentChanged = (hex: string, rgb: string, id: string): void => {
      AppStorage.setOrCreate('themeAccent', hex);
      AppStorage.setOrCreate('themeAccentRgb', rgb);
      AppStorage.setOrCreate('themeAccentId', id);
    };
    StreamService.getInstance().init(this.context, true);
    ThemeService.getInstance().init(this.context);
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onCreate');
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageCreate');
    UiEnvService.getInstance().init(this.context);
    windowStage.loadContent('pages/Connect', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, 'Succeeded in loading the content.');
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onForeground');
    StreamService.getInstance().setAppForeground(true);
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onBackground');
    StreamService.getInstance().setAppForeground(false);
  }
}
