import {
  Condition, DeviceState, EnvState, ExecLog, Rule, Scene, AppData, METRIC_LABEL,
  defaultDevices, defaultEnv, defaultRules, defaultScenes, STATUS_ACTIVE, STATUS_BLOCKED, STATUS_OFFLINE
} from '../model/Models';
import {
  runOnce, validateRule, describeRuleCondition, describeAction, nowText, findDevice,
  nextSceneIndex, RuleListener, RunResult
} from '../logic/RuleEngine';
import { RuleStore } from '../logic/RuleStore';
import { LogRepository } from '../logic/LogRepository';
import {
  publishRuleResult, subscribeRuleResult, subscribeDrillTick, unsubscribeAll, publishDrillTick, RuleEvent
} from '../logic/EventBus';
import { common } from '@kit.AbilityKit';

/** 把引擎产生的结果转成事件发布出去 */
class EventBridge implements RuleListener {
  onResult(result: ExecLog): void {
    publishRuleResult(result);
  }
}

@Entry
@Component
struct Index {
  @State tabIdx: number = 0;
  @State env: EnvState = defaultEnv();
  @State devices: DeviceState[] = defaultDevices();
  @State rules: Rule[] = defaultRules();
  @State logs: ExecLog[] = [];
  @State seq: number = 0;
  @State toast: string = '';
  @State restored: boolean = false;

  // 历史统计（RDB）
  @State histTotal: number = 0;
  @State cntActive: number = 0;
  @State cntBlocked: number = 0;
  @State cntOffline: number = 0;
  @State logFilter: string = '全部';

  // 自动演练
  @State drillOn: boolean = false;
  @State drillRound: number = 0;
  @State drillTotal: number = 6;
  @State drillScene: string = '';

  // 规则编辑器
  @State editOpen: boolean = false;
  @State editId: string = '';
  @State fName: string = '';
  @State fMetric: string = 'temperature';
  @State fOp: string = '>';
  @State fValue: string = '28';
  @State fTwo: boolean = false;
  @State fMetric2: string = 'humidity';
  @State fOp2: string = '>';
  @State fValue2: string = '70';
  @State fDevice: string = 'light';
  @State fSetOn: boolean = true;
  @State fLevel: string = '70';
  @State fPriority: string = '5';
  @State fError: string = '';

  private store: RuleStore = new RuleStore();
  private logRepo: LogRepository = new LogRepository();
  private scenes: Scene[] = defaultScenes();
  private drillTimer: number = -1;

  aboutToAppear(): void {
    subscribeRuleResult((event: RuleEvent) => {
      this.onRuleEvent(event);
    });
    subscribeDrillTick((round: number, total: number, scene: string) => {
      this.drillRound = round;
      this.drillTotal = total;
      this.drillScene = scene;
    });
    this.bootstrap();
  }

  aboutToDisappear(): void {
    this.stopDrill();
    unsubscribeAll();
  }

  private async bootstrap(): Promise<void> {
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      await this.store.init(ctx);
      await this.logRepo.init(ctx);
      const data = await this.store.load();
      if (data !== null && data.rules !== undefined && data.rules.length > 0) {
        this.env = data.env;
        this.devices = data.devices;
        this.rules = data.rules;
        this.seq = data.seq === undefined ? 0 : data.seq;
        this.restored = true;
        this.toast = '已恢复上次保存的规则与设备状态';
      } else {
        this.restored = false;
        this.toast = '首次运行，已载入 5 条内置规则';
        this.persist();
      }
      await this.reloadLogs();
    } catch (err) {
      this.toast = '本地存储初始化失败，已使用默认数据';
    }
  }

  private onRuleEvent(event: RuleEvent): void {
    const log: ExecLog = {
      seq: event.seq,
      time: event.time,
      ruleName: event.ruleName,
      condition: event.condition,
      change: event.change,
      status: event.status
    };
    const merged: ExecLog[] = [log].concat(this.logs);
    this.logs = merged.slice(0, 100);
    this.histTotal += 1;
    if (log.status === STATUS_ACTIVE) {
      this.cntActive += 1;
    } else if (log.status === STATUS_BLOCKED) {
      this.cntBlocked += 1;
    } else if (log.status === STATUS_OFFLINE) {
      this.cntOffline += 1;
    }
    this.logRepo.append(log);
  }

  private async reloadLogs(): Promise<void> {
    this.logs = await this.logRepo.recent(60);
    this.histTotal = await this.logRepo.total();
    const counts = await this.logRepo.countByStatus();
    this.cntActive = counts.get(STATUS_ACTIVE) === undefined ? 0 : counts.get(STATUS_ACTIVE) as number;
    this.cntBlocked = counts.get(STATUS_BLOCKED) === undefined ? 0 : counts.get(STATUS_BLOCKED) as number;
    this.cntOffline = counts.get(STATUS_OFFLINE) === undefined ? 0 : counts.get(STATUS_OFFLINE) as number;
  }

  private persist(): void {
    const data: AppData = {
      env: this.env,
      devices: this.devices,
      rules: this.rules,
      seq: this.seq
    };
    this.store.save(data);
  }

  private runRules(): void {
    const listener: RuleListener = new EventBridge();
    const result: RunResult = runOnce(this.rules, this.env, this.devices, this.seq, nowText(), listener);
    this.devices = result.devices;
    this.seq = result.seqEnd;
    let text: string = '执行 ' + result.triggered + ' 条，冲突被覆盖 ' + result.blocked + ' 条';
    if (result.failed > 0) {
      text = text + '，失败 ' + result.failed + ' 条';
    }
    if (result.triggered === 0 && result.blocked === 0 && result.failed === 0) {
      text = '本轮没有规则命中，环境未达到任何条件';
    }
    this.toast = text;
    this.persist();
  }

  private startDrill(): void {
    if (this.drillOn) {
      this.stopDrill();
      this.toast = '已停止自动演练';
      return;
    }
    this.drillOn = true;
    this.drillRound = 0;
    this.drillScene = '';
    this.toast = '自动演练开始：每 3 秒切换一组场景并执行规则';
    this.drillTimer = setInterval(() => {
      this.drillStep();
    }, 3000);
  }

  private drillStep(): void {
    if (!this.drillOn) {
      return;
    }
    if (this.drillRound >= this.drillTotal) {
      this.stopDrill();
      this.toast = '自动演练结束，共执行 ' + this.drillTotal + ' 轮';
      return;
    }
    const index: number = this.drillRound % this.scenes.length;
    const scene: Scene = this.scenes[index];
    this.drillRound += 1;
    this.env = { temperature: scene.env.temperature, humidity: scene.env.humidity, light: scene.env.light };
    publishDrillTick(this.drillRound, this.drillTotal, scene.name);
    this.runRules();
  }

  private stopDrill(): void {
    this.drillOn = false;
    if (this.drillTimer >= 0) {
      clearInterval(this.drillTimer);
      this.drillTimer = -1;
    }
  }

  private applyScene(s: Scene): void {
    this.env = { temperature: s.env.temperature, humidity: s.env.humidity, light: s.env.light };
    this.toast = '已切换到「' + s.name + '」环境，可运行规则查看联动';
    this.persist();
  }

  private toggleDevice(id: string): void {
    const next: DeviceState[] = [];
    for (let i = 0; i < this.devices.length; i++) {
      const d = this.devices[i];
      next.push({
        id: d.id, name: d.name, icon: d.icon, unit: d.unit,
        on: d.id === id ? !d.on : d.on,
        level: d.level, minLevel: d.minLevel, maxLevel: d.maxLevel, offline: d.offline
      });
    }
    this.devices = next;
    this.persist();
  }

  private toggleOffline(id: string): void {
    const next: DeviceState[] = [];
    for (let i = 0; i < this.devices.length; i++) {
      const d = this.devices[i];
      next.push({
        id: d.id, name: d.name, icon: d.icon, unit: d.unit, on: d.on,
        level: d.level, minLevel: d.minLevel, maxLevel: d.maxLevel,
        offline: d.id === id ? !d.offline : d.offline
      });
    }
    this.devices = next;
    this.toast = '设备在线状态已切换，离线设备上的规则会记为失败';
    this.persist();
  }

  private setDeviceLevel(id: string, level: number): void {
    const next: DeviceState[] = [];
    for (let i = 0; i < this.devices.length; i++) {
      const d = this.devices[i];
      next.push({
        id: d.id, name: d.name, icon: d.icon, unit: d.unit, on: d.on,
        level: d.id === id ? Math.round(level) : d.level,
        minLevel: d.minLevel, maxLevel: d.maxLevel, offline: d.offline
      });
    }
    this.devices = next;
  }

  private toggleRule(id: string): void {
    const next: Rule[] = [];
    for (let i = 0; i < this.rules.length; i++) {
      const r = this.rules[i];
      next.push({
        id: r.id, name: r.name, conds: r.conds, deviceId: r.deviceId,
        setOn: r.setOn, setLevel: r.setLevel, priority: r.priority,
        enabled: r.id === id ? !r.enabled : r.enabled
      });
    }
    this.rules = next;
    this.persist();
  }

  private deleteRule(id: string): void {
    const next: Rule[] = [];
    for (let i = 0; i < this.rules.length; i++) {
      if (this.rules[i].id !== id) {
        next.push(this.rules[i]);
      }
    }
    this.rules = next;
    if (this.editId === id) {
      this.editOpen = false;
    }
    this.toast = '规则已删除';
    this.persist();
  }

  private openNewRule(): void {
    this.editId = '';
    this.fName = '';
    this.fMetric = 'temperature';
    this.fOp = '>';
    this.fValue = '28';
    this.fTwo = false;
    this.fMetric2 = 'humidity';
    this.fOp2 = '>';
    this.fValue2 = '70';
    this.fDevice = 'light';
    this.fSetOn = true;
    this.fLevel = '70';
    this.fPriority = '5';
    this.fError = '';
    this.editOpen = true;
  }

  private openEditRule(r: Rule): void {
    this.editId = r.id;
    this.fName = r.name;
    this.fMetric = r.conds[0].metric;
    this.fOp = r.conds[0].op;
    this.fValue = r.conds[0].value.toString();
    if (r.conds.length > 1) {
      this.fTwo = true;
      this.fMetric2 = r.conds[1].metric;
      this.fOp2 = r.conds[1].op;
      this.fValue2 = r.conds[1].value.toString();
    } else {
      this.fTwo = false;
    }
    this.fDevice = r.deviceId;
    this.fSetOn = r.setOn;
    this.fLevel = r.setLevel.toString();
    this.fPriority = r.priority.toString();
    this.fError = '';
    this.editOpen = true;
  }

  private saveRule(): void {
    const conds: Condition[] = [{
      metric: this.fMetric as 'temperature', op: this.fOp as '>', value: Number(this.fValue)
    }];
    if (this.fTwo) {
      conds.push({
        metric: this.fMetric2 as 'temperature', op: this.fOp2 as '>', value: Number(this.fValue2)
      });
    }
    const candidate: Rule = {
      id: this.editId === '' ? 'r' + Date.now() : this.editId,
      name: this.fName.trim(),
      conds: conds,
      deviceId: this.fDevice,
      setOn: this.fSetOn,
      setLevel: this.fLevel.trim() === '' ? -1 : Number(this.fLevel),
      priority: Number(this.fPriority),
      enabled: true
    };
    const err: string = validateRule(candidate, this.devices, this.rules);
    if (err.length > 0) {
      this.fError = err;
      return;
    }
    if (this.editId === '') {
      this.rules = this.rules.concat([candidate]);
      this.toast = '已新增规则「' + candidate.name + '」';
    } else {
      const next: Rule[] = [];
      for (let i = 0; i < this.rules.length; i++) {
        next.push(this.rules[i].id === this.editId ? candidate : this.rules[i]);
      }
      this.rules = next;
      this.toast = '已更新规则「' + candidate.name + '」';
    }
    this.editOpen = false;
    this.fError = '';
    this.persist();
  }

  private resetAll(): void {
    this.rules = defaultRules();
    this.devices = defaultDevices();
    this.env = defaultEnv();
    this.seq = 0;
    this.toast = '已恢复默认规则与设备状态';
    this.persist();
  }

  private async clearLogs(): Promise<void> {
    this.stopDrill();
    await this.logRepo.clearAll();
    this.logs = [];
    this.histTotal = 0;
    this.cntActive = 0;
    this.cntBlocked = 0;
    this.cntOffline = 0;
    this.logFilter = '全部';
  }

  private envLabel(metric: string): string {
    if (metric === 'temperature') {
      return '温度';
    }
    if (metric === 'humidity') {
      return '湿度';
    }
    return '光照';
  }

  private envUnit(metric: string): string {
    if (metric === 'temperature') {
      return '℃';
    }
    if (metric === 'humidity') {
      return '%';
    }
    return 'lx';
  }

  private envMin(metric: string): number {
    return metric === 'temperature' ? 10 : 0;
  }

  private envMax(metric: string): number {
    if (metric === 'temperature') {
      return 40;
    }
    if (metric === 'humidity') {
      return 100;
    }
    return 1000;
  }

  private envVal(metric: string): number {
    if (metric === 'temperature') {
      return this.env.temperature;
    }
    if (metric === 'humidity') {
      return this.env.humidity;
    }
    return this.env.light;
  }

  private setEnv(metric: string, v: number): void {
    if (metric === 'temperature') {
      this.env = { temperature: v, humidity: this.env.humidity, light: this.env.light };
    } else if (metric === 'humidity') {
      this.env = { temperature: this.env.temperature, humidity: v, light: this.env.light };
    } else {
      this.env = { temperature: this.env.temperature, humidity: this.env.humidity, light: v };
    }
  }

  private visibleLogs(): ExecLog[] {
    if (this.logFilter === '全部') {
      return this.logs;
    }
    const out: ExecLog[] = [];
    for (let i = 0; i < this.logs.length; i++) {
      if (this.logs[i].status === this.logFilter) {
        out.push(this.logs[i]);
      }
    }
    return out;
  }

  @Builder
  chip(text: string, active: boolean, onTap: () => void) {
    Text(text)
      .fontSize(12)
      .fontColor(active ? '#FFFFFF' : '#374151')
      .backgroundColor(active ? '#2563EB' : '#E5E7EB')
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .borderRadius(10)
      .margin({ right: 6, bottom: 4 })
      .onClick(onTap)
  }

  @Builder
  deviceCard(d: DeviceState) {
    Column() {
      Row() {
        Text(d.name.substring(0, 1))
          .fontSize(15).fontWeight(FontWeight.Bold).fontColor('#FFFFFF')
          .textAlign(TextAlign.Center).width(32).height(32).lineHeight(32)
          .borderRadius(10)
          .backgroundColor(d.offline ? '#9CA3AF' : (d.on ? '#2563EB' : '#9CA3AF'))
        Column() {
          Text(d.name).fontSize(14).fontWeight(FontWeight.Medium).fontColor('#111827')
          Text(d.offline ? '离线' : (d.on ? '开 · ' + d.level + d.unit : '关'))
            .fontSize(10).fontColor('#6B7280')
        }
        .alignItems(HorizontalAlign.Start)
        .margin({ left: 6 })
        .layoutWeight(1)
        Text(d.on ? '开' : '关')
          .fontSize(11).fontColor(d.on ? '#FFFFFF' : '#4B5563')
          .backgroundColor(d.on ? '#16A34A' : '#E5E7EB')
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(8)
          .onClick(() => {
            this.toggleDevice(d.id);
          })
      }
      .width('100%')

      Row() {
        Text(d.offline ? '离线（点击恢复在线）' : '在线（点击置为离线）')
          .fontSize(10)
          .fontColor(d.offline ? '#B91C1C' : '#0F766E')
          .onClick(() => {
            this.toggleOffline(d.id);
          })
        Blank()
      }
      .width('100%')
      .margin({ top: 4 })

      Slider({ value: d.level, min: d.minLevel, max: d.maxLevel, step: 1 })
        .width('100%')
        .enabled(d.on && !d.offline)
        .margin({ top: 2 })
        .onChange((value: number) => {
          this.setDeviceLevel(d.id, value);
        })
    }
    .width('48%')
    .padding(9)
    .margin({ bottom: 8 })
    .borderRadius(12)
    .backgroundColor(d.offline ? '#F3F4F6' : '#FFFFFF')
    .border({ width: 1, color: '#E5E7EB' })
  }

  @Builder
  ruleCard(r: Rule) {
    Column() {
      Row() {
        Text(r.name).fontSize(15).fontWeight(FontWeight.Medium).fontColor('#111827').layoutWeight(1)
        Text('P' + r.priority)
          .fontSize(11).fontColor('#FFFFFF')
          .backgroundColor(r.priority >= 7 ? '#DC2626' : '#2563EB')
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(6)
        Toggle({ type: ToggleType.Switch, isOn: r.enabled })
          .margin({ left: 8 })
          .onChange(() => {
            this.toggleRule(r.id);
          })
      }
      .width('100%')
      Text('当 ' + describeRuleCondition(r))
        .fontSize(12).fontColor('#374151').margin({ top: 4 }).width('100%')
      Text('执行 ' + describeAction(r, this.devices))
        .fontSize(12).fontColor('#0F766E').margin({ top: 2 }).width('100%')
      Row() {
        Text('编辑').fontSize(12).fontColor('#2563EB').margin({ right: 16 })
          .onClick(() => {
            this.openEditRule(r);
          })
        Text('删除').fontSize(12).fontColor('#B91C1C')
          .onClick(() => {
            this.deleteRule(r.id);
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
      .margin({ top: 6 })
    }
    .width('100%')
    .padding(12)
    .margin({ bottom: 8 })
    .borderRadius(12)
    .backgroundColor(r.enabled ? '#FFFFFF' : '#F3F4F6')
    .border({ width: 1, color: '#E5E7EB' })
  }

  @Builder
  envRow(metric: string) {
    Column() {
      Row() {
        Text(this.envLabel(metric)).fontSize(13).fontColor('#374151')
        Blank()
        Text(this.envVal(metric) + this.envUnit(metric))
          .fontSize(13).fontWeight(FontWeight.Medium).fontColor('#111827')
      }
      .width('100%')
      Slider({ value: this.envVal(metric), min: this.envMin(metric), max: this.envMax(metric), step: 1 })
        .width('100%')
        .onChange((v: number) => {
          this.setEnv(metric, Math.round(v));
        })
    }
    .width('100%')
    .margin({ bottom: 2 })
  }

  @Builder
  panelView() {
    Scroll() {
      Column() {
        Text('环境场景').fontSize(12).fontColor('#6B7280').width('100%')
        Row() {
          ForEach(this.scenes, (s: Scene) => {
            this.chip(s.name, false, () => {
              this.applyScene(s);
            })
          }, (s: Scene) => s.id)
        }
        .width('100%')
        .margin({ top: 4 })

        Column() {
          this.envRow('temperature');
          this.envRow('humidity');
          this.envRow('light');
        }
        .width('100%')
        .padding(10)
        .margin({ top: 6 })
        .borderRadius(12)
        .backgroundColor('#FFFFFF')
        .border({ width: 1, color: '#E5E7EB' })

        Row({ space: 8 }) {
          Button(this.drillOn ? '停止演练' : '自动演练')
            .layoutWeight(1).height(40).fontSize(15)
            .backgroundColor(this.drillOn ? '#B91C1C' : '#0F766E')
            .onClick(() => {
              this.startDrill();
            })
          Button('运行一次规则')
            .layoutWeight(1.4).height(40).fontSize(15)
            .backgroundColor('#111827')
            .onClick(() => {
              this.runRules();
            })
        }
        .width('100%')
        .margin({ top: 10 })

        Text(this.drillOn
          ? '演练中 ' + this.drillRound + '/' + this.drillTotal + '：当前场景「' + this.drillScene + '」'
          : this.toast)
          .fontSize(11)
          .fontColor(this.drillOn ? '#0F766E' : '#B45309')
          .width('100%')
          .margin({ top: 6 })

        Text('设备状态').fontSize(12).fontColor('#6B7280').width('100%').margin({ top: 6 })
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
          ForEach(this.devices, (d: DeviceState) => {
            this.deviceCard(d);
          }, (d: DeviceState) => d.id + '|' + d.on + '|' + d.level + '|' + d.offline)
        }
        .width('100%')
        .margin({ top: 4 })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 20 })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
  }

  @Builder
  rulesView() {
    Scroll() {
      Column() {
        Row() {
          Text('共 ' + this.rules.length + ' 条规则').fontSize(13).fontColor('#6B7280').layoutWeight(1)
          Button('新建规则').height(32).fontSize(13)
            .onClick(() => {
              this.openNewRule();
            })
        }
        .width('100%')
        .margin({ bottom: 8 })

        if (this.editOpen) {
          Column() {
            Text(this.editId === '' ? '新建规则' : '编辑规则')
              .fontSize(14).fontWeight(FontWeight.Bold).fontColor('#111827').width('100%')

            TextInput({ placeholder: '规则名称', text: this.fName })
              .height(36).fontSize(13).margin({ top: 8 })
              .onChange((v: string) => {
                this.fName = v;
              })

            Text('条件一').fontSize(12).fontColor('#6B7280').width('100%').margin({ top: 8 })
            Row() {
              ForEach(['temperature', 'humidity', 'light'], (m: string) => {
                this.chip(METRIC_LABEL[m], this.fMetric === m, () => {
                  this.fMetric = m;
                })
              }, (m: string) => 'm-' + m)
            }
            .width('100%')
            Row() {
              ForEach(['>', '<', '>=', '<='], (o: string) => {
                this.chip(o, this.fOp === o, () => {
                  this.fOp = o;
                })
              }, (o: string) => 'o-' + o)
              TextInput({ text: this.fValue }).type(InputType.Number).layoutWeight(1).height(32).fontSize(13)
                .onChange((v: string) => {
                  this.fValue = v;
                })
            }
            .width('100%')

            Row() {
              Text('加第二个条件（且）').fontSize(12).fontColor('#374151').layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.fTwo })
                .onChange((v: boolean) => {
                  this.fTwo = v;
                })
            }
            .width('100%')
            .margin({ top: 8 })

            if (this.fTwo) {
              Row() {
                ForEach(['temperature', 'humidity', 'light'], (m: string) => {
                  this.chip(METRIC_LABEL[m], this.fMetric2 === m, () => {
                    this.fMetric2 = m;
                  })
                }, (m: string) => 'm2-' + m)
              }
              .width('100%')
              Row() {
                ForEach(['>', '<', '>=', '<='], (o: string) => {
                  this.chip(o, this.fOp2 === o, () => {
                    this.fOp2 = o;
                  })
                }, (o: string) => 'o2-' + o)
                TextInput({ text: this.fValue2 }).type(InputType.Number).layoutWeight(1).height(32).fontSize(13)
                  .onChange((v: string) => {
                    this.fValue2 = v;
                  })
              }
              .width('100%')
            }

            Text('目标设备').fontSize(12).fontColor('#6B7280').width('100%').margin({ top: 8 })
            Row() {
              ForEach(this.devices, (d: DeviceState) => {
                this.chip(d.name, this.fDevice === d.id, () => {
                  this.fDevice = d.id;
                })
              }, (d: DeviceState) => 'dv-' + d.id)
            }
            .width('100%')

            Row() {
              Text('动作').fontSize(12).fontColor('#6B7280')
              this.chip('开', this.fSetOn, () => {
                this.fSetOn = true;
              })
              this.chip('关', !this.fSetOn, () => {
                this.fSetOn = false;
              })
            }
            .width('100%')
            .margin({ top: 8 })

            Row() {
              Text('档位').fontSize(12).fontColor('#374151')
              TextInput({ text: this.fLevel }).type(InputType.Number).width(70).height(32).fontSize(13)
                .margin({ left: 6 })
                .onChange((v: string) => {
                  this.fLevel = v;
                })
              Text('优先级').fontSize(12).fontColor('#374151').margin({ left: 12 })
              TextInput({ text: this.fPriority }).type(InputType.Number).width(60).height(32).fontSize(13)
                .margin({ left: 6 })
                .onChange((v: string) => {
                  this.fPriority = v;
                })
            }
            .width('100%')
            .margin({ top: 8 })

            if (this.fError.length > 0) {
              Text(this.fError).fontSize(12).fontColor('#DC2626').width('100%').margin({ top: 6 })
            }

            Row() {
              Button('取消').height(32).fontSize(13).backgroundColor('#9CA3AF').layoutWeight(1)
                .onClick(() => {
                  this.editOpen = false;
                  this.fError = '';
                })
              Button('保存').height(32).fontSize(13).layoutWeight(1).margin({ left: 8 })
                .onClick(() => {
                  this.saveRule();
                })
            }
            .width('100%')
            .margin({ top: 10 })
          }
          .width('100%')
          .padding(12)
          .margin({ bottom: 10 })
          .borderRadius(12)
          .backgroundColor('#F9FAFB')
          .border({ width: 1, color: '#D1D5DB' })
        }

        ForEach(this.rules, (r: Rule) => {
          this.ruleCard(r);
        }, (r: Rule) => r.id + '|' + r.priority + '|' + r.enabled + '|' + r.name + '|' + r.deviceId + '|' +
          r.setLevel + '|' + describeRuleCondition(r))

        Button('恢复默认规则')
          .width('100%').height(36).fontSize(13).backgroundColor('#6B7280').margin({ top: 8 })
          .onClick(() => {
            this.resetAll();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 20 })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
  }

  @Builder
  logsView() {
    Column() {
      Row() {
        Text('执行日志').fontSize(14).fontWeight(FontWeight.Medium).fontColor('#111827')
        Blank()
        Text('清空').fontSize(12).fontColor('#B91C1C')
          .onClick(() => {
            this.clearLogs();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 2 })

      Text('历史共 ' + this.histTotal + ' 条 · 生效 ' + this.cntActive + ' · 被覆盖 ' + this.cntBlocked +
        ' · 设备离线 ' + this.cntOffline)
        .fontSize(11).fontColor('#6B7280').width('100%').padding({ left: 16, right: 16, bottom: 4 })

      Row() {
        ForEach(['全部', '生效', '被覆盖', '设备离线'], (f: string) => {
          this.chip(f, this.logFilter === f, () => {
            this.logFilter = f;
          })
        }, (f: string) => 'lf-' + f)
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      List({ space: 6 }) {
        if (this.visibleLogs().length === 0) {
          ListItem() {
            Text(this.histTotal === 0
              ? '还没有执行记录，回到「面板」点“运行一次规则”或“自动演练”'
              : '当前筛选下没有记录')
              .fontSize(12).fontColor('#9CA3AF').width('100%').padding({ top: 30 })
          }
        }
        ForEach(this.visibleLogs(), (l: ExecLog) => {
          ListItem() {
            Column() {
              Row() {
                Text('#' + l.seq).fontSize(11).fontColor('#6B7280')
                Text(l.time).fontSize(11).fontColor('#6B7280').margin({ left: 6 })
                Blank()
                Text(l.status)
                  .fontSize(11).fontColor('#FFFFFF')
                  .backgroundColor(l.status === '生效' ? '#16A34A'
                    : (l.status === '被覆盖' ? '#F59E0B' : '#DC2626'))
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(6)
              }
              .width('100%')
              Text(l.ruleName).fontSize(13).fontWeight(FontWeight.Medium).fontColor('#111827').margin({ top: 4 })
              Text(l.condition).fontSize(11).fontColor('#6B7280').width('100%')
              Text(l.change).fontSize(12).fontColor('#0F766E').width('100%').margin({ top: 2 })
            }
            .width('100%')
            .padding(10)
            .borderRadius(10)
            .backgroundColor('#FFFFFF')
            .border({ width: 1, color: '#E5E7EB' })
          }
        }, (l: ExecLog) => l.seq + '|' + l.time + '|' + l.ruleName + '|' + l.status)
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 16, right: 16 })
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
  }

  build() {
    Column() {
      Row() {
        Text('智宿联动').fontSize(24).fontWeight(FontWeight.Bold).fontColor('#111827')
        Blank()
        Text(this.restored ? '已恢复存档' : '本地存档')
          .fontSize(11).fontColor('#FFFFFF')
          .backgroundColor(this.restored ? '#16A34A' : '#6B7280')
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(8)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 4 })

      Tabs({ barPosition: BarPosition.End, index: this.tabIdx }) {
        TabContent() {
          this.panelView();
        }.tabBar('面板')

        TabContent() {
          this.rulesView();
        }.tabBar('规则')

        TabContent() {
          this.logsView();
        }.tabBar('日志')
      }
      .layoutWeight(1)
      .barMode(BarMode.Fixed)
      .onChange((index: number) => {
        this.tabIdx = index;
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F3F4F6')
  }
}
