import {
  Condition, DeviceState, EnvState, ExecLog, Rule, METRIC_LABEL, METRIC_UNIT, cloneDevices,
  STATUS_ACTIVE, STATUS_BLOCKED, STATUS_OFFLINE, STATUS_ERROR
} from '../model/Models';

export interface RunResult {
  devices: DeviceState[];
  logs: ExecLog[];
  seqEnd: number;
  triggered: number;
  blocked: number;
  failed: number;
}

/** 执行结果监听器：页面用它将结果转成事件发布出去 */
export interface RuleListener {
  onResult(result: ExecLog): void;
}

function envValue(metric: string, env: EnvState): number {
  if (metric === 'temperature') {
    return env.temperature;
  }
  if (metric === 'humidity') {
    return env.humidity;
  }
  return env.light;
}

export function evalCondition(c: Condition, env: EnvState): boolean {
  const v: number = envValue(c.metric, env);
  if (c.op === '>') {
    return v > c.value;
  }
  if (c.op === '<') {
    return v < c.value;
  }
  if (c.op === '>=') {
    return v >= c.value;
  }
  if (c.op === '<=') {
    return v <= c.value;
  }
  return false;
}

/** 规则命中：所有条件按“与”组合 */
export function evalRule(rule: Rule, env: EnvState): boolean {
  if (!rule.enabled) {
    return false;
  }
  if (rule.conds.length === 0) {
    return false;
  }
  for (let i = 0; i < rule.conds.length; i++) {
    if (!evalCondition(rule.conds[i], env)) {
      return false;
    }
  }
  return true;
}

export function describeCondition(c: Condition): string {
  return METRIC_LABEL[c.metric] + c.op + c.value + METRIC_UNIT[c.metric];
}

export function describeRuleCondition(rule: Rule): string {
  const parts: string[] = [];
  for (let i = 0; i < rule.conds.length; i++) {
    parts.push(describeCondition(rule.conds[i]));
  }
  return parts.join(' 且 ');
}

export function findDevice(devices: DeviceState[], id: string): DeviceState | undefined {
  for (let i = 0; i < devices.length; i++) {
    if (devices[i].id === id) {
      return devices[i];
    }
  }
  return undefined;
}

export function describeAction(rule: Rule, devices: DeviceState[]): string {
  const d = findDevice(devices, rule.deviceId);
  const name: string = d === undefined ? rule.deviceId : d.name;
  let text: string = name + (rule.setOn ? ' 开' : ' 关');
  if (rule.setLevel >= 0) {
    text = text + '，档位 ' + rule.setLevel;
  }
  return text;
}

/** 保存前校验；返回空串表示通过 */
export function validateRule(rule: Rule, devices: DeviceState[], existing: Rule[]): string {
  const name: string = rule.name.trim();
  if (name.length === 0) {
    return '规则名称不能为空';
  }
  if (name.length > 20) {
    return '规则名称不能超过 20 个字';
  }
  if (rule.conds.length === 0) {
    return '至少需要一条触发条件';
  }
  for (let i = 0; i < rule.conds.length; i++) {
    const c = rule.conds[i];
    if (Number.isNaN(c.value)) {
      return '条件阈值必须是数字';
    }
    if (c.metric === 'temperature' && (c.value < 10 || c.value > 40)) {
      return '温度阈值应在 10~40℃ 之间';
    }
    if (c.metric === 'humidity' && (c.value < 0 || c.value > 100)) {
      return '湿度阈值应在 0~100% 之间';
    }
    if (c.metric === 'light' && (c.value < 0 || c.value > 1000)) {
      return '光照阈值应在 0~1000lx 之间';
    }
  }
  if (findDevice(devices, rule.deviceId) === undefined) {
    return '目标设备不存在';
  }
  if (rule.setLevel !== -1) {
    const d = findDevice(devices, rule.deviceId);
    if (d !== undefined && (rule.setLevel < d.minLevel || rule.setLevel > d.maxLevel)) {
      return '档位应在 ' + d.minLevel + '~' + d.maxLevel + ' 之间';
    }
  }
  if (rule.priority < 1 || rule.priority > 9) {
    return '优先级应在 1~9 之间';
  }
  for (let i = 0; i < existing.length; i++) {
    if (existing[i].name === name && existing[i].id !== rule.id) {
      return '已存在同名规则';
    }
  }
  return '';
}

function applyToDevice(d: DeviceState, rule: Rule): string {
  const before: string = (d.on ? '开' : '关') + (rule.setLevel >= 0 ? '/' + d.level : '');
  d.on = rule.setOn;
  if (rule.setLevel >= 0) {
    d.level = rule.setLevel;
  }
  const after: string = (d.on ? '开' : '关') + (rule.setLevel >= 0 ? '/' + d.level : '');
  return d.name + ' ' + before + ' → ' + after;
}

function pushLog(logs: ExecLog[], listener: RuleListener | undefined, log: ExecLog): void {
  logs.push(log);
  if (listener !== undefined) {
    listener.onResult(log);
  }
}

/**
 * 执行一轮规则：
 * 1) 按优先级降序（同优先级按 id 升序）；
 * 2) 条件不满足跳过；
 * 3) 设备离线记“设备离线”，不改设备；
 * 4) 设备已被更高优先级规则占用记“被覆盖”；
 * 5) 其余生效并写开关/档位。
 */
export function runOnce(rules: Rule[], env: EnvState, devices: DeviceState[], seqStart: number,
  timeText: string, listener?: RuleListener): RunResult {
  const next: DeviceState[] = cloneDevices(devices);
  const sorted: Rule[] = [];
  for (let i = 0; i < rules.length; i++) {
    sorted.push(rules[i]);
  }
  sorted.sort((a: Rule, b: Rule) => {
    if (a.priority !== b.priority) {
      return b.priority - a.priority;
    }
    return a.id < b.id ? -1 : 1;
  });

  const logs: ExecLog[] = [];
  const claimed: Map<string, string> = new Map<string, string>();
  let seq: number = seqStart;
  let triggered: number = 0;
  let blocked: number = 0;
  let failed: number = 0;

  for (let i = 0; i < sorted.length; i++) {
    const rule = sorted[i];
    if (!evalRule(rule, env)) {
      continue;
    }
    const target = findDevice(next, rule.deviceId);
    if (target === undefined) {
      seq += 1;
      pushLog(logs, listener, {
        seq: seq, time: timeText, ruleName: rule.name,
        condition: describeRuleCondition(rule), change: '目标设备不存在，已跳过', status: STATUS_ERROR
      });
      failed += 1;
      continue;
    }
    if (target.offline) {
      seq += 1;
      failed += 1;
      pushLog(logs, listener, {
        seq: seq, time: timeText, ruleName: rule.name,
        condition: describeRuleCondition(rule), change: target.name + ' 离线，动作未下发', status: STATUS_OFFLINE
      });
      continue;
    }
    if (claimed.has(rule.deviceId)) {
      seq += 1;
      blocked += 1;
      const winner: string = claimed.get(rule.deviceId) as string;
      pushLog(logs, listener, {
        seq: seq, time: timeText, ruleName: rule.name,
        condition: describeRuleCondition(rule), change: '与「' + winner + '」冲突，未执行', status: STATUS_BLOCKED
      });
      continue;
    }
    const change: string = applyToDevice(target, rule);
    claimed.set(rule.deviceId, rule.name);
    triggered += 1;
    seq += 1;
    pushLog(logs, listener, {
      seq: seq, time: timeText, ruleName: rule.name,
      condition: describeRuleCondition(rule), change: change, status: STATUS_ACTIVE
    });
  }
  return { devices: next, logs: logs, seqEnd: seq, triggered: triggered, blocked: blocked, failed: failed };
}

/** 自动演练：按场景顺序循环取下一个下标 */
export function nextSceneIndex(current: number, total: number): number {
  if (total <= 0) {
    return 0;
  }
  return (current + 1) % total;
}

export function nowText(): string {
  const d: Date = new Date();
  const p = (n: number): string => (n < 10 ? '0' + n : '' + n);
  return p(d.getHours()) + ':' + p(d.getMinutes()) + ':' + p(d.getSeconds());
}
