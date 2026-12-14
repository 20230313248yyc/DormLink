import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { AppData } from '../model/Models';
import { BusinessError } from '@kit.BasicServicesKit';

const PREF_NAME: string = 'dormlink_prefs';
const KEY_DATA: string = 'app_data';

/** 轻量配置仓储：环境、设备、规则、序号（Preferences） */
export class RuleStore {
  private pref: preferences.Preferences | undefined = undefined;

  async init(context: common.UIAbilityContext): Promise<void> {
    if (this.pref !== undefined) {
      return;
    }
    this.pref = await preferences.getPreferences(context, { name: PREF_NAME } as preferences.Options);
  }

  async save(data: AppData): Promise<boolean> {
    if (this.pref === undefined) {
      return false;
    }
    try {
      await this.pref.put(KEY_DATA, JSON.stringify(data));
      await this.pref.flush();
      return true;
    } catch (err) {
      const e = err as BusinessError;
      console.error('[DormLink] save config failed code=' + e.code);
      return false;
    }
  }

  async load(): Promise<AppData | null> {
    if (this.pref === undefined) {
      return null;
    }
    try {
      const text: string = await this.pref.get(KEY_DATA, '') as string;
      if (text.length === 0) {
        return null;
      }
      return JSON.parse(text) as AppData;
    } catch (err) {
      const e = err as BusinessError;
      console.error('[DormLink] load config failed code=' + e.code);
      return null;
    }
  }
}
