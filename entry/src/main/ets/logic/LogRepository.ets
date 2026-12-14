import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { ExecLog } from '../model/Models';

const DB_CONFIG: relationalStore.StoreConfig = {
  name: 'dormlink.db',
  securityLevel: relationalStore.SecurityLevel.S1
};

const SQL_CREATE: string =
  'CREATE TABLE IF NOT EXISTS exec_log (' +
  'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
  'seq INTEGER NOT NULL, ' +
  'ts TEXT NOT NULL, ' +
  'rule_name TEXT NOT NULL, ' +
  'condition TEXT NOT NULL, ' +
  'change TEXT NOT NULL, ' +
  'status TEXT NOT NULL)';

/** 执行日志仓储：历史记录落 RDB，支持按条数、状态查询 */
export class LogRepository {
  private store: relationalStore.RdbStore | undefined = undefined;

  async init(context: common.Context): Promise<void> {
    if (this.store !== undefined) {
      return;
    }
    this.store = await relationalStore.getRdbStore(context, DB_CONFIG);
    await this.store.executeSql(SQL_CREATE);
  }

  get ready(): boolean {
    return this.store !== undefined;
  }

  async append(log: ExecLog): Promise<boolean> {
    if (this.store === undefined) {
      return false;
    }
    try {
      const values: relationalStore.ValuesBucket = {
        'seq': log.seq,
        'ts': log.time,
        'rule_name': log.ruleName,
        'condition': log.condition,
        'change': log.change,
        'status': log.status
      };
      await this.store.insert('exec_log', values);
      return true;
    } catch (err) {
      const e = err as BusinessError;
      console.error('[DormLink] insert log failed code=' + e.code);
      return false;
    }
  }

  async recent(limit: number): Promise<ExecLog[]> {
    const out: ExecLog[] = [];
    if (this.store === undefined) {
      return out;
    }
    try {
      const rs = await this.store.querySql(
        'SELECT seq, ts, rule_name, condition, change, status FROM exec_log ORDER BY id DESC LIMIT ' + limit);
      while (rs.goToNextRow()) {
        out.push({
          seq: rs.getLong(rs.getColumnIndex('seq')),
          time: rs.getString(rs.getColumnIndex('ts')),
          ruleName: rs.getString(rs.getColumnIndex('rule_name')),
          condition: rs.getString(rs.getColumnIndex('condition')),
          change: rs.getString(rs.getColumnIndex('change')),
          status: rs.getString(rs.getColumnIndex('status'))
        });
      }
      rs.close();
    } catch (err) {
      const e = err as BusinessError;
      console.error('[DormLink] query log failed code=' + e.code);
    }
    return out;
  }

  /** 按状态统计历史条数，返回 Map<状态, 条数> */
  async countByStatus(): Promise<Map<string, number>> {
    const result: Map<string, number> = new Map<string, number>();
    if (this.store === undefined) {
      return result;
    }
    try {
      const rs = await this.store.querySql('SELECT status AS st, COUNT(*) AS cnt FROM exec_log GROUP BY status');
      while (rs.goToNextRow()) {
        result.set(rs.getString(rs.getColumnIndex('st')), rs.getLong(rs.getColumnIndex('cnt')));
      }
      rs.close();
    } catch (err) {
      const e = err as BusinessError;
      console.error('[DormLink] count log failed code=' + e.code);
    }
    return result;
  }

  async total(): Promise<number> {
    if (this.store === undefined) {
      return 0;
    }
    try {
      const rs = await this.store.querySql('SELECT COUNT(*) AS cnt FROM exec_log');
      let n: number = 0;
      if (rs.goToNextRow()) {
        n = rs.getLong(rs.getColumnIndex('cnt'));
      }
      rs.close();
      return n;
    } catch (err) {
      return 0;
    }
  }

  async clearAll(): Promise<void> {
    if (this.store === undefined) {
      return;
    }
    await this.store.executeSql('DELETE FROM exec_log');
  }
}
