// Read-only data access for the assistant. Every number comes from Supabase rows or ESP32 messages.
import { TIME_ZONE } from './vi-time.mjs';

export const SAFETY_GAP_MS = 30000;      // ESP32 publishes every ~5 s; a longer silence is a data gap.
const metricColumns = { temp: 'temperature', hum: 'humidity', lux: 'lux' };
const limits = { temp: [-40, 80], hum: [0, 100], lux: [0, 200000] };

export class HomeDataError extends Error {
  constructor(code, status) { super(code); this.code = code; this.status = status; }
}

export class HomeData {
  constructor(reader, { commandLog, maxRows = 60000, cacheMs = 30000 } = {}) {
    this.reader = reader; this.commandLog = commandLog; this.maxRows = maxRows; this.cacheMs = cacheMs;
    this.cache = new Map(); this.rpc = {};
  }
  get device() { return this.reader.device; }

  async call(path, { method = 'GET', body, count = false } = {}) {
    const { url, key, device, fetcher } = this.reader;
    if (!url || !key || !device) throw new HomeDataError('not_configured');
    let response;
    try {
      response = await fetcher(url + '/rest/v1/' + path, {
        method, body: body === undefined ? undefined : JSON.stringify(body), signal: AbortSignal.timeout(12000),
        headers: { apikey: key, Authorization: `Bearer ${key}`, 'Content-Type': 'application/json', ...(count ? { Prefer: 'count=exact' } : {}) },
      });
    } catch { throw new HomeDataError('unreachable'); }
    if (!response.ok) {
      let detail; try { detail = await response.json(); } catch { /* ignore */ }
      const missing = ['PGRST202', 'PGRST205', '42883', '42P01'].includes(detail?.code) || response.status === 404;
      throw new HomeDataError(missing ? 'missing' : 'http_' + response.status, response.status);
    }
    const data = await response.json();
    const total = Number(response.headers?.get?.('content-range')?.split('/')[1]);
    return { data, total: Number.isFinite(total) ? total : null };
  }

  cached(key, load) {
    const hit = this.cache.get(key);
    if (hit && Date.now() - hit.at < this.cacheMs) return hit.value;
    const value = load();
    this.cache.set(key, { at: Date.now(), value });
    value.catch(() => this.cache.delete(key));
    if (this.cache.size > 200) this.cache.delete(this.cache.keys().next().value);
    return value;
  }

  range(range) { return { start: new Date(range.start).toISOString(), end: new Date(range.end).toISOString() }; }

  /** avg/min/max with the time of the extremes, first/last values and data gaps. */
  async sensorStats(range, metric) {
    return this.cached(`stats:${metric}:${range.start}:${range.end}`, async () => {
      if (this.rpc.sensorStats !== false) {
        try {
          const { start, end } = this.range(range);
          const { data } = await this.call('rpc/home_sensor_stats', { method: 'POST', body: {
            p_device: this.device, p_start: start, p_end: end, p_metric: metricColumns[metric] } });
          this.rpc.sensorStats = true;
          return normalizeStats(data);
        } catch (error) {
          if (error.code !== 'missing') throw error;
          this.rpc.sensorStats = false; // SQL migration not installed yet: compute from rows.
        }
      }
      return statsFromRows(await this.sensorRows(range, metric), metric, range);
    });
  }

  async sensorRows(range, metric) {
    const climate = metric !== 'lux';
    return this.cached(`rows:${climate ? 'dht' : 'lux'}:${range.start}:${range.end}`, async () => {
      const { start, end } = this.range(range);
      const params = new URLSearchParams({ device_id: 'eq.' + this.device, order: 'created_at.asc,id.asc',
        and: `(created_at.gte.${start},created_at.lt.${end})`,
        select: climate ? 'created_at,temperature,humidity' : 'created_at,lux:payload->>lux' });
      if (!climate) params.set('topic', 'eq.esp32/bh1750/data');
      const rows = [];
      let partial = false;
      for (let offset = 0; ; offset += 1000) {
        params.set('limit', '1000'); params.set('offset', String(offset));
        const { data } = await this.call((climate ? 'dht_data?' : 'mqtt_messages?') + params);
        if (!Array.isArray(data)) throw new HomeDataError('bad_response');
        rows.push(...data);
        if (data.length < 1000) break;
        if (rows.length >= this.maxRows) { partial = true; break; }
      }
      rows.partial = partial;
      return rows;
    });
  }

  async latestSensor(metric) {
    const climate = metric !== 'lux';
    const params = new URLSearchParams({ device_id: 'eq.' + this.device, order: 'created_at.desc', limit: '1',
      select: climate ? 'created_at,temperature,humidity' : 'created_at,lux:payload->>lux' });
    if (!climate) { params.set('topic', 'eq.esp32/bh1750/data'); params.set('payload->>lux', 'not.is.null'); }
    const { data } = await this.call((climate ? 'dht_data?' : 'mqtt_messages?') + params);
    const row = data?.[0];
    const value = Number(row?.[metricColumns[metric]]);
    return row && Number.isFinite(value) ? { value, at: Date.parse(row.created_at) } : null;
  }

  async lastSeen() {
    const params = new URLSearchParams({ device_id: 'eq.' + this.device, select: 'created_at', order: 'created_at.desc', limit: '1' });
    const { data } = await this.call('mqtt_messages?' + params);
    return data?.[0] ? Date.parse(data[0].created_at) : null;
  }

  /** Runs the installed home_activity_history RPC in ≤31-day windows. */
  async activity(range, group, bucket = 'day') {
    return this.cached(`activity:${group}:${bucket}:${range.start}:${range.end}`, async () => {
      const summary = new Map(), events = [];
      for (let start = range.start; start < range.end;) {
        const end = Math.min(start + 31 * 86400000, range.end);
        const { data } = await this.call('rpc/home_activity_history', { method: 'POST', body: {
          p_device: this.device, p_group: group, p_start: new Date(start).toISOString(), p_end: new Date(end).toISOString(),
          p_bucket: bucket, p_timezone: TIME_ZONE } });
        if (!Array.isArray(data?.summary)) throw new HomeDataError('bad_response');
        for (const row of data.summary) {
          const sum = summary.get(row.entity) ?? { entity: row.entity, observed: false };
          sum.observed ||= Boolean(row.observed);
          for (const key of ['on_count', 'off_count', 'on_seconds', 'coverage_seconds', 'samples', 'alerts', 'opened',
            'rfid_opened', 'app_opened', 'denied', 'security_alarms']) sum[key] = (sum[key] ?? 0) + (Number(row[key]) || 0);
          summary.set(row.entity, sum);
        }
        for (const event of data.events ?? []) events.push({ ...event, at: Date.parse(event.at) });
        start = end;
      }
      events.sort((a, b) => b.at - a.at);
      return { summary: Object.fromEntries(summary), events };
    });
  }

  /** Latest confirmed ON/OFF transition of a device, searching backwards up to 90 days. */
  async lastDeviceEvent(entity, action, now, limitRange) {
    const stop = limitRange?.start ?? now - 90 * 86400000;
    let newer = [];
    for (let end = limitRange?.end ?? now; end > stop;) {
      const start = Math.max(stop, end - 7 * 86400000);
      const { events } = await this.activity({ start, end }, 'devices', 'day');
      const mine = events.filter(e => e.entity === entity);
      const match = mine.find(e => !action || e.action === action);
      if (match) {
        const next = [...newer, ...mine].filter(e => e.at > match.at && e.action !== match.action)
          .sort((a, b) => a.at - b.at)[0];
        return { ...match, next: next ?? null };
      }
      newer = [...mine, ...newer];
      end = start;
    }
    return null;
  }

  async gasPeak(range, threshold) {
    const field = threshold ? 'details->threshold' : 'value';
    const params = new URLSearchParams({ device_id: 'eq.' + this.device, kind: 'eq.safety', entity: 'eq.gas',
      select: 'occurred_at,value,details', order: field + '.desc,occurred_at.asc', limit: '1',
      [field]: 'not.is.null' });
    if (threshold) params.set('details->>threshold', 'not.is.null');
    if (range) {
      const { start, end } = this.range(range);
      params.set('and', `(occurred_at.gte.${start},occurred_at.lt.${end})`);
    }
    const { data } = await this.call('home_activity_records?' + params);
    return data[0];
  }

  async recordCount(kind, entity, range) {
    const { start, end } = this.range(range);
    const params = new URLSearchParams({ device_id: 'eq.' + this.device, kind: 'eq.' + kind, entity: 'eq.' + entity,
      and: `(occurred_at.gte.${start},occurred_at.lt.${end})`, select: 'occurred_at', order: 'occurred_at.desc', limit: '1' });
    const { data, total } = await this.call('home_activity_records?' + params, { count: true });
    return { total: total ?? (data?.length ?? 0), last: data?.[0] ? Date.parse(data[0].occurred_at) : null };
  }

  /** Groups DETECTED samples into real alert episodes (start, end, duration). */
  async safetyEpisodes(entity, range, now) {
    return this.cached(`episodes:${entity}:${range.start}:${range.end}`, async () => {
      const { start, end } = this.range(range);
      const params = new URLSearchParams({ device_id: 'eq.' + this.device, kind: 'eq.safety', entity: 'eq.' + entity,
        state: 'eq.true', and: `(occurred_at.gte.${start},occurred_at.lt.${end})`, select: 'occurred_at,value',
        order: 'occurred_at.asc,id.asc' });
      const times = [];
      for (let offset = 0; ; offset += 1000) {
        params.set('limit', '1000'); params.set('offset', String(offset));
        const { data } = await this.call('home_activity_records?' + params);
        times.push(...data.map(row => Date.parse(row.occurred_at)));
        if (data.length < 1000 || times.length >= this.maxRows) break;
      }
      const episodes = [];
      for (const time of times) {
        const last = episodes.at(-1);
        if (last && time - last.lastSeen <= SAFETY_GAP_MS) { last.lastSeen = time; last.samples++; }
        else episodes.push({ start: time, lastSeen: time, samples: 1 });
      }
      // Resolve how the latest episodes ended (cleared, data gap or still active).
      const [coverage] = await Promise.all([this.recordCount('safety', entity, range),
        ...episodes.slice(-10).map(episode => this.resolveEnd(entity, episode, now))]);
      for (const episode of episodes.slice(0, -10)) { episode.end = episode.lastSeen; episode.endKind = 'approx'; }
      return { episodes, records: coverage.total, lastRecord: coverage.last };
    });
  }

  async resolveEnd(entity, episode, now) {
    const params = new URLSearchParams({ device_id: 'eq.' + this.device, kind: 'eq.safety', entity: 'eq.' + entity,
      occurred_at: 'gt.' + new Date(episode.lastSeen).toISOString(), select: 'occurred_at,state',
      order: 'occurred_at.asc,id.asc', limit: '1' });
    const { data } = await this.call('home_activity_records?' + params);
    const next = data?.[0];
    if (!next) {
      episode.end = null;
      episode.endKind = now - episode.lastSeen <= SAFETY_GAP_MS ? 'ongoing' : 'no_data';
    } else if (Date.parse(next.occurred_at) - episode.lastSeen <= SAFETY_GAP_MS) {
      episode.end = Date.parse(next.occurred_at); episode.endKind = 'cleared';
    } else {
      episode.end = null; episode.endKind = 'gap'; episode.resumedAt = Date.parse(next.occurred_at);
    }
    return episode;
  }

  /** The most recent alert episode of a sensor, whenever it happened. */
  async lastSafetyEpisode(entity, now) {
    const base = { device_id: 'eq.' + this.device, kind: 'eq.safety', entity: 'eq.' + entity, state: 'eq.true',
      select: 'occurred_at', order: 'occurred_at.desc,id.desc' };
    const { data } = await this.call('home_activity_records?' + new URLSearchParams({ ...base, limit: '1' }));
    if (!data?.[0]) return null;
    const lastSeen = Date.parse(data[0].occurred_at);
    let start = lastSeen, samples = 1, cursor = lastSeen;
    for (let page = 0; page < 20; page++) {
      const params = new URLSearchParams({ ...base, limit: '500', occurred_at: 'lt.' + new Date(cursor).toISOString() });
      const { data: rows } = await this.call('home_activity_records?' + params);
      let stopped = false;
      for (const row of rows) {
        const time = Date.parse(row.occurred_at);
        if (start - time > SAFETY_GAP_MS) { stopped = true; break; }
        start = time; samples++;
      }
      if (stopped || rows.length < 500) break;
      cursor = start;
    }
    return this.resolveEnd(entity, { start, lastSeen, samples }, now);
  }

  /** Door security alarms paired into episodes. */
  async doorAlarmEpisodes(range, now) {
    const { start, end } = this.range(range);
    const params = new URLSearchParams({ device_id: 'eq.' + this.device, kind: 'eq.access', entity: 'eq.door',
      action: 'in.(security_alarm,security_cleared)', and: `(occurred_at.gte.${start},occurred_at.lt.${end})`,
      select: 'occurred_at,action', order: 'occurred_at.asc,id.asc', limit: '2000' });
    const { data } = await this.call('home_activity_records?' + params);
    const episodes = [];
    for (const row of data ?? []) {
      const time = Date.parse(row.occurred_at);
      const open = episodes.at(-1);
      if (row.action === 'security_alarm') {
        if (!open || open.end !== null) episodes.push({ start: time, lastSeen: time, end: null, endKind: 'ongoing' });
      } else if (open && open.end === null) { open.end = time; open.endKind = 'cleared'; }
    }
    for (const episode of episodes) if (episode.end === null && now - episode.start > 3600000) episode.endKind = 'no_data';
    return { episodes, records: null };
  }

  async lastDoorAlarm(now) {
    const params = new URLSearchParams({ device_id: 'eq.' + this.device, kind: 'eq.access', entity: 'eq.door',
      action: 'eq.security_alarm', select: 'occurred_at', order: 'occurred_at.desc', limit: '1' });
    const { data } = await this.call('home_activity_records?' + params);
    if (!data?.[0]) return null;
    const startAt = Date.parse(data[0].occurred_at);
    const { episodes } = await this.doorAlarmEpisodes({ start: startAt, end: now }, now);
    return episodes[0] ?? { start: startAt, end: null, endKind: 'no_data' };
  }

  async lastDoorEvent(action = 'opened') {
    const params = new URLSearchParams({ device_id: 'eq.' + this.device, kind: 'eq.access', entity: 'eq.door',
      action: 'eq.' + action, select: 'occurred_at,details', order: 'occurred_at.desc', limit: '1' });
    const { data } = await this.call('home_activity_records?' + params);
    return data?.[0] ? { at: Date.parse(data[0].occurred_at), details: data[0].details ?? {} } : null;
  }

  /** Latest moment the servo door state changed to open/closed, from the 5-second state records. */
  async lastDoorStateChange(open) {
    const row = async (state, op, at, order) => {
      const params = new URLSearchParams({ device_id: 'eq.' + this.device, kind: 'eq.state', entity: 'eq.door',
        state: 'eq.' + state, select: 'occurred_at', order: 'occurred_at.' + order, limit: '1' });
      if (at) params.set('occurred_at', `${op}.${new Date(at).toISOString()}`);
      const { data } = await this.call('home_activity_records?' + params);
      return data?.[0] ? Date.parse(data[0].occurred_at) : null;
    };
    const opposite = await row(!open, null, null, 'desc');
    if (opposite === null) return null;
    const next = await row(open, 'gt', opposite, 'asc');
    if (next !== null) return { at: next };
    const lastTarget = await row(open, 'lt', opposite, 'desc');
    if (lastTarget === null) return null;
    const earlier = await row(!open, 'lt', lastTarget, 'desc');
    if (earlier === null) return null;
    const change = await row(open, 'gt', earlier, 'asc');
    return change === null ? null : { at: change };
  }

  /** Door opened/closed: RFID/app events when present, otherwise the servo state transition. */
  async lastDoorChange(action) {
    const [event, state] = await Promise.all([this.lastDoorEvent(action), this.lastDoorStateChange(action === 'opened')]);
    if (event && (!state || event.at >= state.at - 15000)) return event;
    return state ? { at: state.at, details: { source: 'state' } } : event;
  }
}

function normalizeStats(raw) {
  const time = value => value ? Date.parse(value) : null;
  const num = value => value === null || value === undefined ? null : Number(value);
  return { samples: Number(raw?.samples) || 0, avg: num(raw?.avg), min: num(raw?.min), max: num(raw?.max),
    minAt: time(raw?.min_at), maxAt: time(raw?.max_at), firstAt: time(raw?.first_at), lastAt: time(raw?.last_at),
    first: num(raw?.first_v), last: num(raw?.last_v), maxGap: num(raw?.max_gap_s), gapSeconds: num(raw?.gap_seconds) ?? 0,
    partial: false };
}

export function statsFromRows(rows, metric, range) {
  const column = metricColumns[metric];
  const [low, high] = limits[metric];
  const stats = { samples: 0, avg: null, min: null, max: null, minAt: null, maxAt: null, firstAt: null, lastAt: null,
    first: null, last: null, maxGap: null, gapSeconds: 0, partial: Boolean(rows.partial) };
  let sum = 0, previous = null;
  for (const row of rows) {
    const raw = row[column];
    const value = raw === null || raw === undefined || String(raw).trim() === '' ? NaN : Number(raw);
    if (!Number.isFinite(value) || value < low || value > high) continue;
    const at = Date.parse(row.created_at);
    stats.samples++; sum += value;
    if (stats.min === null || value < stats.min) { stats.min = value; stats.minAt = at; }
    if (stats.max === null || value > stats.max) { stats.max = value; stats.maxAt = at; }
    if (stats.firstAt === null) { stats.firstAt = at; stats.first = value; }
    stats.lastAt = at; stats.last = value;
    if (previous !== null) {
      const gap = (at - previous) / 1000;
      stats.maxGap = Math.max(stats.maxGap ?? 0, gap);
      if (gap > 60) stats.gapSeconds += gap;
    }
    previous = at;
  }
  if (stats.samples) stats.avg = sum / stats.samples;
  stats.range = range;
  return stats;
}
