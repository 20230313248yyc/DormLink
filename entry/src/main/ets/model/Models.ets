export type Metric = 'temperature' | 'humidity' | 'light';
export type Op = '>' | '<' | '>=' | '<=';

export interface EnvState {
  temperature: number;
  humidity: number;
  light: number;
}

export interface DeviceState {
  id: string;
  name: string;
  icon: string;
  unit: string;
  on: boolean;
  level: number;
  minLevel: number;
  maxLevel: number;
  offline: boolean;
}

export interface Condition {
  metric: Metric;
  op: Op;
  value: number;
}

export interface Rule {
  id: string;
  name: string;
  conds: Condition[];
  deviceId: string;
  setOn: boolean;
  setLevel: number; // -1 表示不改变档位
  priority: number;
  enabled: boolean;
}

export interface ExecLog {
  seq: number;
  time: string;
  ruleName: string;
  condition: string;
  change: string;
  status: string;
}

export interface Scene {
  id: string;
  name: string;
  desc: string;
  env: EnvState;
}

/** 轻量配置：设备、规则、环境、序号（Preferences） */
export interface AppData {
  env: EnvState;
  devices: DeviceState[];
  rules: Rule[];
  seq: number;
}

export const STATUS_ACTIVE: string = '生效';
export const STATUS_BLOCKED: string = '被覆盖';
export const STATUS_OFFLINE: string = '设备离线';
export const STATUS_ERROR: string = '异常';

export const METRIC_LABEL: Record<string, string> = {
  'temperature': '温度',
  'humidity': '湿度',
  'light': '光照'
};

export const METRIC_UNIT: Record<string, string> = {
  'temperature': '℃',
  'humidity': '%',
  'light': 'lx'
};

export function defaultDevices(): DeviceState[] {
  return [
    { id: 'light', name: '主灯', icon: '主', unit: '%', on: false, level: 60, minLevel: 0, maxLevel: 100, offline: false },
    { id: 'aircon', name: '空调', icon: '空', unit: '℃', on: false, level: 26, minLevel: 16, maxLevel: 30, offline: false },
    { id: 'curtain', name: '窗帘', icon: '帘', unit: '%', on: true, level: 100, minLevel: 0, maxLevel: 100, offline: false },
    { id: 'humidifier', name: '加湿器', icon: '湿', unit: '档', on: false, level: 1, minLevel: 1, maxLevel: 3, offline: false }
  ];
}

export function defaultEnv(): EnvState {
  return { temperature: 26, humidity: 55, light: 500 };
}

export function defaultRules(): Rule[] {
  return [
    {
      id: 'r1',
      name: '高温开空调',
      conds: [{ metric: 'temperature', op: '>', value: 28 }],
      deviceId: 'aircon',
      setOn: true,
      setLevel: 24,
      priority: 5,
      enabled: true
    },
    {
      id: 'r2',
      name: '闷热除湿',
      conds: [
        { metric: 'humidity', op: '>', value: 70 },
        { metric: 'temperature', op: '>', value: 26 }
      ],
      deviceId: 'aircon',
      setOn: true,
      setLevel: 24,
      priority: 7,
      enabled: true
    },
    {
      id: 'r3',
      name: '光线不足开灯',
      conds: [{ metric: 'light', op: '<', value: 200 }],
      deviceId: 'light',
      setOn: true,
      setLevel: 70,
      priority: 6,
      enabled: true
    },
    {
      id: 'r4',
      name: '睡前关灯拉帘',
      conds: [{ metric: 'light', op: '<', value: 50 }],
      deviceId: 'curtain',
      setOn: true,
      setLevel: 0,
      priority: 8,
      enabled: true
    },
    {
      id: 'r5',
      name: '空气干燥加湿',
      conds: [{ metric: 'humidity', op: '<', value: 40 }],
      deviceId: 'humidifier',
      setOn: true,
      setLevel: 2,
      priority: 4,
      enabled: true
    }
  ];
}

export function defaultScenes(): Scene[] {
  return [
    {
      id: 's1',
      name: '回宿舍',
      desc: '傍晚 28℃ / 湿度45% / 光照600lx',
      env: { temperature: 28, humidity: 45, light: 600 }
    },
    {
      id: 's2',
      name: '深夜',
      desc: '24℃ / 湿度60% / 光照30lx',
      env: { temperature: 24, humidity: 60, light: 30 }
    },
    {
      id: 's3',
      name: '潮湿闷热',
      desc: '31℃ / 湿度85% / 光照300lx',
      env: { temperature: 31, humidity: 85, light: 300 }
    }
  ];
}

export function cloneDevices(list: DeviceState[]): DeviceState[] {
  const out: DeviceState[] = [];
  for (let i = 0; i < list.length; i++) {
    const d = list[i];
    out.push({
      id: d.id, name: d.name, icon: d.icon, unit: d.unit,
      on: d.on, level: d.level, minLevel: d.minLevel, maxLevel: d.maxLevel,
      offline: d.offline
    });
  }
  return out;
}

export function cloneRules(list: Rule[]): Rule[] {
  const out: Rule[] = [];
  for (let i = 0; i < list.length; i++) {
    const r = list[i];
    const conds: Condition[] = [];
    for (let j = 0; j < r.conds.length; j++) {
      const c = r.conds[j];
      conds.push({ metric: c.metric, op: c.op, value: c.value });
    }
    out.push({
      id: r.id, name: r.name, conds: conds, deviceId: r.deviceId,
      setOn: r.setOn, setLevel: r.setLevel, priority: r.priority, enabled: r.enabled
    });
  }
  return out;
}
