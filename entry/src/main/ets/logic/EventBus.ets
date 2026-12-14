import { emitter } from '@kit.BasicServicesKit';
import { ExecLog } from '../model/Models';

/** 规则执行事件：引擎每产生一条执行结果就发一次 */
export interface RuleEvent {
  seq: number;
  time: string;
  ruleName: string;
  condition: string;
  change: string;
  status: string;
}

export const EVENT_RULE_RESULT: number = 1001;
export const EVENT_DRILL_TICK: number = 1002;

function pack(value: string): emitter.EventData {
  const bag: Record<string, string> = { 'payload': value };
  return { data: bag };
}

export function publishRuleResult(log: ExecLog): void {
  const event: RuleEvent = {
    seq: log.seq,
    time: log.time,
    ruleName: log.ruleName,
    condition: log.condition,
    change: log.change,
    status: log.status
  };
  const inner: emitter.InnerEvent = { eventId: EVENT_RULE_RESULT };
  emitter.emit(inner, pack(JSON.stringify(event)));
}

export function publishDrillTick(round: number, total: number, sceneName: string): void {
  const bag: Record<string, string> = {
    'round': round.toString(),
    'total': total.toString(),
    'scene': sceneName
  };
  const data: emitter.EventData = { data: bag };
  const inner: emitter.InnerEvent = { eventId: EVENT_DRILL_TICK };
  emitter.emit(inner, data);
}

export function subscribeRuleResult(callback: (event: RuleEvent) => void): void {
  emitter.on({ eventId: EVENT_RULE_RESULT }, (data: emitter.EventData) => {
    if (data.data === undefined) {
      return;
    }
    const bag = data.data as Record<string, string>;
    const raw: string = bag['payload'];
    if (raw === undefined || raw.length === 0) {
      return;
    }
    callback(JSON.parse(raw) as RuleEvent);
  });
}

export function subscribeDrillTick(callback: (round: number, total: number, scene: string) => void): void {
  emitter.on({ eventId: EVENT_DRILL_TICK }, (data: emitter.EventData) => {
    if (data.data === undefined) {
      return;
    }
    const bag = data.data as Record<string, string>;
    callback(Number(bag['round']), Number(bag['total']), bag['scene']);
  });
}

export function unsubscribeAll(): void {
  emitter.off(EVENT_RULE_RESULT);
  emitter.off(EVENT_DRILL_TICK);
}
