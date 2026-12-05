import { DatabaseSync } from 'node:sqlite';
import { createHash, randomBytes, randomUUID } from 'node:crypto';
export const secret = () => randomBytes(32).toString('base64url');
export const hash = value => createHash('sha256').update(value).digest('hex');
export class Store {
  constructor(file = ':memory:') {
    this.db = new DatabaseSync(file);
    this.db.exec(`PRAGMA journal_mode=WAL; PRAGMA foreign_keys=ON;
      CREATE TABLE IF NOT EXISTS accounts (id TEXT PRIMARY KEY);
      CREATE TABLE IF NOT EXISTS credentials (digest TEXT PRIMARY KEY, account TEXT NOT NULL, kind TEXT NOT NULL, client TEXT, expires INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS clients (id TEXT PRIMARY KEY, data TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS grants (digest TEXT PRIMARY KEY, data TEXT NOT NULL, expires INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS workouts (account TEXT, id TEXT, data TEXT NOT NULL, PRIMARY KEY(account,id));
      CREATE TABLE IF NOT EXISTS sessions (account TEXT, id TEXT, data TEXT NOT NULL, PRIMARY KEY(account,id));
      CREATE TABLE IF NOT EXISTS commands (seq INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT UNIQUE, account TEXT, data TEXT NOT NULL, receipt TEXT);
    `);
  }
  transaction(fn) { this.db.exec('BEGIN IMMEDIATE'); try { const result = fn(); this.db.exec('COMMIT'); return result; } catch (e) { this.db.exec('ROLLBACK'); throw e; } }
  issue(account, kind, client = null, lifetime = 3600) {
    const token = secret(); this.db.prepare('INSERT INTO credentials VALUES (?,?,?,?,?)').run(hash(token), account, kind, client, Date.now() + lifetime * 1000); return token;
  }
  authenticate(token, kind) { return this.db.prepare('SELECT * FROM credentials WHERE digest=? AND kind=? AND expires>?').get(hash(token ?? ''), kind, Date.now()); }
  grant(data, lifetime = 300) { const token = secret(); this.db.prepare('INSERT INTO grants VALUES (?,?,?)').run(hash(token), JSON.stringify(data), Date.now() + lifetime * 1000); return token; }
  peek(token) { const row = this.db.prepare('SELECT * FROM grants WHERE digest=? AND expires>?').get(hash(token ?? ''), Date.now()); return row && JSON.parse(row.data); }
  consume(token) { const data = this.peek(token); if (data) this.db.prepare('DELETE FROM grants WHERE digest=?').run(hash(token)); return data; }
  enqueue(account, command) {
    const pending = this.db.prepare('SELECT count(*) AS n FROM commands WHERE account=? AND receipt IS NULL').get(account).n;
    if (pending >= 1000) throw new Error('Sync your iPhone before adding more changes.');
    const id = randomUUID().toUpperCase(); const data = { ...command, id };
    this.db.prepare('INSERT INTO commands(id,account,data) VALUES (?,?,?)').run(id, account, JSON.stringify(data));
    return { commandID: id, status: 'waiting_for_phone', message: 'Saved on server. The iPhone must sync before Apple Workout receives it.', openAppURL: 'watchworkoutpro://sync' };
  }
  putWorkout(account, workout) { this.db.prepare('INSERT OR REPLACE INTO workouts VALUES (?,?,?)').run(account, workout.id, JSON.stringify(workout)); }
  workout(account, id) { const row = this.db.prepare('SELECT data FROM workouts WHERE account=? AND id=?').get(account, id.toUpperCase()); if (!row) throw new Error('Workout not found.'); return JSON.parse(row.data); }
  list(table, account) { return this.db.prepare(`SELECT data FROM ${table} WHERE account=?`).all(account).map(r => JSON.parse(r.data)); }
  commands(account) {
    const rows = this.db.prepare('SELECT data FROM commands WHERE account=? AND receipt IS NULL ORDER BY seq LIMIT 100').all(account);
    const commands = []; let bytes = 0;
    for (const row of rows) {
      const size = Buffer.byteLength(row.data);
      if (commands.length && bytes + size > 2000000) break;
      commands.push(JSON.parse(row.data)); bytes += size;
    }
    return commands;
  }
  receipt(account, id, receipt) {
    const row = this.db.prepare('SELECT data FROM commands WHERE account=? AND id=?').get(account, id);
    if (!row) throw new Error('Command not found.');
    this.db.prepare('UPDATE commands SET receipt=? WHERE account=? AND id=?').run(JSON.stringify(receipt), account, id);
    return JSON.parse(row.data);
  }
  status(account, id) { const row = this.db.prepare('SELECT receipt FROM commands WHERE account=? AND id=?').get(account, id); if (!row) throw new Error('Command not found.'); return row.receipt ? JSON.parse(row.receipt) : { status: 'waiting_for_phone' }; }
  close() { this.db.close(); }
}
