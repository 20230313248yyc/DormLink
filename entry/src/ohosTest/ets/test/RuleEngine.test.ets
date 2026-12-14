import { describe, it, expect } from '@ohos/hypium';
import { AppData, Condition, DeviceState, EnvState, Rule, ExecLog, defaultDevices, defaultRules } from '../../../main/ets/model/Models';
import {
  evalCondition, evalRule, runOnce, validateRule, nextSceneIndex, RunResult, RuleListener
} from '../../../main/ets/logic/RuleEngine';
import { publishRuleResult, subscribeRuleResult, RuleEvent, unsubscribeAll } from '../../../main/ets/logic/EventBus';

function env(t: number, h: number, l: number): EnvState {
  return { temperature: t, humidity: h, light: l };
}

function cond(metric: string, op: string, value: number): Condition {
  return { metric: metric as 'temperature', op: op as '>', value: value };
}

function rule(id: string, name: string, conds: Condition[], deviceId: string, setOn: boolean,
  setLevel: number, priority: number, enabled: boolean): Rule {
  return {
    id: id, name: name, conds: conds, deviceId: deviceId, setOn: setOn,
    setLevel: setLevel, priority: priority, enabled: enabled
  };
}

function withOffline(id: string, offline: boolean): DeviceState[] {
  const list: DeviceState[] = defaultDevices();
  const out: DeviceState[] = [];
  for (let i = 0; i < list.length; i++) {
    const d = list[i];
    out.push({
      id: d.id, name: d.name, icon: d.icon, unit: d.unit, on: d.on, level: d.level,
      minLevel: d.minLevel, maxLevel: d.maxLevel,
      offline: d.id === id ? offline : d.offline
    });
  }
  return out;
}

class CollectListener implements RuleListener {
  public items: ExecLog[] = [];
  onResult(result: ExecLog): void {
    this.items.push(result);
  }
}

export default function ruleEngineTest() {
  describe('RuleEngineTest', () => {
    // 1 正常：单条件命中
    it('normal_single_condition_hit', 0, () => {
      const r: Rule = rule('t1', '高温开空调', [cond('temperature', '>', 28)], 'aircon', true, 24, 5, true);
      expect(evalRule(r, env(30, 50, 500))).assertTrue();
      expect(evalRule(r, env(27, 50, 500))).assertFalse();
    })

    // 2 正常：双条件“与”组合
    it('normal_two_condition_and', 0, () => {
      const r: Rule = rule('t2', '闷热除湿', [cond('humidity', '>', 70), cond('temperature', '>', 26)],
        'aircon', true, 24, 7, true);
      expect(evalRule(r, env(30, 80, 400))).assertTrue();
      expect(evalRule(r, env(30, 60, 400))).assertFalse();
      expect(evalRule(r, env(24, 80, 400))).assertFalse();
    })

    // 3 边界：阈值相等
    it('boundary_equal_threshold', 0, () => {
      const gt: Rule = rule('t3', '大于28', [cond('temperature', '>', 28)], 'aircon', true, 24, 5, true);
      const ge: Rule = rule('t4', '大于等于28', [cond('temperature', '>=', 28)], 'aircon', true, 24, 5, true);
      const e: EnvState = env(28, 50, 500);
      expect(evalRule(gt, e)).assertFalse();
      expect(evalRule(ge, e)).assertTrue();
    })

    // 4 边界：极值
    it('boundary_extreme_values', 0, () => {
      const dark: Rule = rule('t5', '全黑开灯', [cond('light', '<', 10)], 'light', true, 80, 6, true);
      expect(evalRule(dark, env(25, 50, 0))).assertTrue();
      expect(evalCondition(cond('humidity', '>', 100), env(25, 100, 0))).assertFalse();
    })

    // 5 异常：空名称
    it('abnormal_empty_name', 0, () => {
      const r: Rule = rule('t7', '   ', [cond('temperature', '>', 28)], 'aircon', true, 24, 5, true);
      expect(validateRule(r, defaultDevices(), [])).assertEqual('规则名称不能为空');
    })

    // 6 异常：阈值越界 / 设备不存在
    it('abnormal_out_of_range', 0, () => {
      const bad: Rule = rule('t8', '温度越界', [cond('temperature', '>', 50)], 'aircon', true, 24, 5, true);
      expect(validateRule(bad, defaultDevices(), [])).assertEqual('温度阈值应在 10~40℃ 之间');
      const noDev: Rule = rule('t9', '设备不存在', [cond('light', '<', 100)], 'tv', true, 10, 5, true);
      expect(validateRule(noDev, defaultDevices(), [])).assertEqual('目标设备不存在');
    })

    // 7 冲突：同设备高优先级生效
    it('conflict_priority_wins', 0, () => {
      const low: Rule = rule('t10', '低温开空调', [cond('temperature', '>', 27)], 'aircon', true, 26, 3, true);
      const high: Rule = rule('t11', '高温强力制冷', [cond('temperature', '>', 29)], 'aircon', true, 16, 9, true);
      const result: RunResult = runOnce([low, high], env(31, 50, 500), defaultDevices(), 0, '10:00:00');
      let aircon: DeviceState | undefined = undefined;
      for (let i = 0; i < result.devices.length; i++) {
        if (result.devices[i].id === 'aircon') {
          aircon = result.devices[i];
        }
      }
      expect(aircon !== undefined).assertTrue();
      expect(aircon!.level).assertEqual(16);
      expect(result.triggered).assertEqual(1);
      expect(result.blocked).assertEqual(1);
      expect(result.logs[1].status).assertEqual('被覆盖');
    })

    // 8 停用规则不执行
    it('disabled_rule_skipped', 0, () => {
      const off: Rule = rule('t12', '已停用', [cond('temperature', '>', 10)], 'light', true, 50, 5, false);
      expect(evalRule(off, env(30, 50, 500))).assertFalse();
    })

    // 9 异常：设备离线，动作未下发
    it('offline_device_skipped', 0, () => {
      const r: Rule = rule('t13', '高温开空调', [cond('temperature', '>', 28)], 'aircon', true, 24, 5, true);
      const result: RunResult = runOnce([r], env(31, 50, 500), withOffline('aircon', true), 0, '10:00:00');
      expect(result.failed).assertEqual(1);
      expect(result.triggered).assertEqual(0);
      expect(result.logs[0].status).assertEqual('设备离线');
      let aircon: DeviceState | undefined = undefined;
      for (let i = 0; i < result.devices.length; i++) {
        if (result.devices[i].id === 'aircon') {
          aircon = result.devices[i];
        }
      }
      expect(aircon!.on).assertFalse();
    })

    // 10 事件：监听器按执行顺序收到结果
    it('listener_receives_results_in_order', 0, () => {
      const low: Rule = rule('t14', '低温开空调', [cond('temperature', '>', 20)], 'aircon', true, 26, 3, true);
      const high: Rule = rule('t15', '高温强力制冷', [cond('temperature', '>', 29)], 'aircon', true, 16, 9, true);
      const light: Rule = rule('t16', '光线不足开灯', [cond('light', '<', 200)], 'light', true, 70, 6, true);
      const listener = new CollectListener();
      const result: RunResult = runOnce([low, high, light], env(31, 50, 100), defaultDevices(), 0, '11:00:00', listener);
      expect(listener.items.length).assertEqual(result.logs.length);
      expect(listener.items[0].ruleName).assertEqual('高温强力制冷');
      expect(listener.items[0].status).assertEqual('生效');
      expect(listener.items[1].ruleName).assertEqual('光线不足开灯');
      expect(listener.items[1].status).assertEqual('生效');
      expect(listener.items[2].status).assertEqual('被覆盖');
    })

    // 11 自动演练：场景下标循环
    it('scene_index_cycles', 0, () => {
      expect(nextSceneIndex(0, 3)).assertEqual(1);
      expect(nextSceneIndex(2, 3)).assertEqual(0);
      expect(nextSceneIndex(0, 0)).assertEqual(0);
    })

    // 12 事件总线：发布后订阅者能收到（事件异步派发）
    it('event_bus_roundtrip', 0, async (done: Function) => {
      let received: string = '';
      subscribeRuleResult((event: RuleEvent) => {
        received = event.ruleName + '|' + event.status;
      });
      const log: ExecLog = {
        seq: 1, time: '12:00:00', ruleName: '测试规则', condition: '温度>28℃',
        change: '空调 关/26 → 开/24', status: '生效'
      };
      publishRuleResult(log);
      await new Promise<void>((resolve: (value: void) => void) => {
        setTimeout(() => {
          resolve();
        }, 400);
      });
      expect(received).assertEqual('测试规则|生效');
      unsubscribeAll();
      done();
    })

    // 13 持久化：配置 JSON 序列化/反序列化往返
    it('config_roundtrip', 0, () => {
      const data: AppData = {
        env: env(31, 85, 300),
        devices: defaultDevices(),
        rules: defaultRules(),
        seq: 7
      };
      const text: string = JSON.stringify(data);
      expect(text.length > 0).assertTrue();
      const back = JSON.parse(text) as AppData;
      expect(back.seq).assertEqual(7);
      expect(back.rules.length).assertEqual(5);
      expect(back.env.humidity).assertEqual(85);
      expect(back.devices.length).assertEqual(4);
    })
  })
}
