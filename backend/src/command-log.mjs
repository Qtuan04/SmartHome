// Durable log of every device command sent by the backend: who sent it, previous/requested/confirmed state,
// send time vs ESP32 confirmation time. Kept locally (JSON) and mirrored to Supabase when the table exists.
import { AsyncLocalStorage } from 'node:async_hooks';
import { existsSync, mkdirSync, readFileSync, renameSync, writeFileSync } from 'node:fs';
import { dirname } from 'node:path';

export const commandSource = new AsyncLocalStorage();
export const withCommandSource = (source, fn) => commandSource.run(source, fn);
export const currentCommandSource = () => commandSource.getStore() ?? 'backend';

const statuses = new Set(['sent', 'confirmed', 'failed', 'timeout', 'rejected']);

export class CommandLog {
  constructor({ file, url, key, device, fetcher = fetch, limit = 2000, now = () => new Date() } = {}) {
    Object.assign(this, { file, url: url?.replace(/\/$/, ''), key, device, fetcher, limit, now });
    this.entries = [];
    this.remote = url && key ? 'unknown' : 'off';
    this.retryAt = 0;
    if (file && existsSync(file)) {
      try { this.entries = JSON.parse(readFileSync(file, 'utf8')).filter(e => e?.request_id); } catch { this.entries = []; }
    }
  }

  persist() {
    if (!this.file) return;
    mkdirSync(dirname(this.file), { recursive: true });
    writeFileSync(this.file + '.tmp', JSON.stringify(this.entries.slice(-this.limit)), { mode: 0o600 });
    renameSync(this.file + '.tmp', this.file);
  }

  /** Inserts or updates an entry by request_id. Local write is synchronous; Supabase mirroring is best effort. */
  record(entry) {
    if (!entry?.request_id || !statuses.has(entry.status)) throw new Error('invalid_command_entry');
    const clean = { ...entry, device_id: entry.device_id ?? this.device, updated_at: this.now().toISOString() };
    const index = this.entries.findIndex(e => e.request_id === clean.request_id);
    if (index >= 0) this.entries[index] = { ...this.entries[index], ...clean };
    else this.entries.push(clean);
    if (this.entries.length > this.limit) this.entries.splice(0, this.entries.length - this.limit);
    try { this.persist(); } catch { /* disk errors must not block device control */ }
    return this.mirror(index >= 0 ? this.entries[index] : clean).catch(() => {});
  }

  async mirror(entry) {
    if (this.remote === 'off' || (this.remote === 'missing' && Date.now() < this.retryAt)) return;
    const response = await this.fetcher(this.url + '/rest/v1/rpc/home_log_device_command', {
      method: 'POST', signal: AbortSignal.timeout(8000),
      headers: { apikey: this.key, Authorization: `Bearer ${this.key}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({ p_entry: entry }),
    });
    if (response.ok) { this.remote = 'ready'; return; }
    let detail; try { detail = await response.json(); } catch { /* ignore */ }
    if (response.status === 404 || detail?.code === 'PGRST202') { this.remote = 'missing'; this.retryAt = Date.now() + 600000; }
  }

  /** Newest first. */
  recent({ target, since, until, limit = 20 } = {}) {
    return this.entries.filter(e => (!target || e.target === target) &&
      (!since || Date.parse(e.sent_at ?? e.created_at) >= since) && (!until || Date.parse(e.sent_at ?? e.created_at) < until))
      .sort((a, b) => Date.parse(b.sent_at ?? b.created_at) - Date.parse(a.sent_at ?? a.created_at)).slice(0, limit);
  }

  /** Command closest to a confirmed state change (used to attribute the source of a transition). */
  near(target, at, windowMs = 15000) {
    return this.entries.filter(e => e.target === target && e.status === 'confirmed' && e.confirmed_at &&
      Math.abs(Date.parse(e.confirmed_at) - at) <= windowMs)
      .sort((a, b) => Math.abs(Date.parse(a.confirmed_at) - at) - Math.abs(Date.parse(b.confirmed_at) - at))[0] ?? null;
  }
}

export const sourceLabels = {
  chat: 'khung chat trợ lý', 'xiaozhi-voice': 'giọng nói Xiaozhi', 'xiaozhi-mcp': 'Xiaozhi (MCP)',
  'auto-rule': 'quy tắc tự động', backend: 'backend', scene: 'ngữ cảnh', local: 'trợ lý IoTHome',
};
