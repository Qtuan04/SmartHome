// Simulated Supabase (PostgREST + RPC) used by the assistant tests. Mirrors the real schema.
export const DEVICE = 'esp32_smarthome_test';
export const L = (d, h, m = 0, s = 0, month = 12) => Date.UTC(2026, month - 1, d, h - 7, m, s);

export function buildDataset() {
  const dht = [], records = [], messages = [];
  let id = 1;
  const add = (row) => records.push({ id: id++, device_id: DEVICE, details: {}, value: null, action: null, state: null, ...row });
  for (const [day, base, hum, lastHour] of [[18, 30, 70, 23], [19, 31, 65, 19]]) {
    for (let h = 0; h <= lastHour; h++) for (let m = 0; m < 60; m++) {
      dht.push({ id: dht.length + 1, device_id: DEVICE, created_at: new Date(L(day, h, m)).toISOString(),
        temperature: +(base - Math.abs(h + m / 60 - 14) * 0.6).toFixed(2), humidity: hum });
    }
  }
  const inEpisode = (t, episodes) => episodes.some(([a, b]) => t >= a && t <= b + 5000);
  const gasEpisodes = [[L(19, 16, 50), L(19, 16, 51)], [L(19, 18, 0), L(19, 18, 0, 20)]];
  const fireEpisodes = [[L(18, 10, 0), L(18, 10, 0, 10)]];
  for (const [entity, episodes] of [['gas', gasEpisodes], ['fire', fireEpisodes]]) {
    for (let t = L(18, 0); t < L(19, 20); t += 600000) if (!inEpisode(t, episodes)) add({ kind: 'safety', entity, state: false, occurred_at: t });
    for (const [a, b] of episodes) {
      for (let t = a; t <= b; t += 5000) add({ kind: 'safety', entity, state: true, occurred_at: t });
      add({ kind: 'safety', entity, state: false, occurred_at: b + 5000 });
    }
  }
  for (let t = L(19, 18, 50); t < L(19, 20); t += 5000) {
    add({ kind: 'state', entity: 'fan', state: t >= L(19, 19) && t < L(19, 19, 30), occurred_at: t });
    add({ kind: 'state', entity: 'light', state: false, occurred_at: t });
  }
  for (let t = L(18, 9, 55); t < L(18, 11, 5); t += 5000) add({ kind: 'state', entity: 'fan', state: t >= L(18, 10) && t < L(18, 11), occurred_at: t });
  add({ kind: 'access', entity: 'door', action: 'opened', details: { source: 'app', name: '' }, occurred_at: L(19, 18, 4) });
  add({ kind: 'access', entity: 'door', action: 'closed', details: { source: 'auto', name: '' }, occurred_at: L(19, 18, 4, 10) });
  add({ kind: 'access', entity: 'door', action: 'security_alarm', occurred_at: L(19, 17, 0) });
  add({ kind: 'access', entity: 'door', action: 'security_cleared', occurred_at: L(19, 17, 2) });
  records.sort((a, b) => a.occurred_at - b.occurred_at || a.id - b.id);
  messages.push({ created_at: new Date(L(19, 19, 59, 35)).toISOString() });
  return { dht, records, messages };
}

function parseFilters(params) {
  const filters = [];
  for (const [key, raw] of params) {
    if (['select', 'order', 'limit', 'offset'].includes(key)) continue;
    if (key === 'and') {
      for (const part of raw.slice(1, -1).split(',')) {
        const [column, op, ...rest] = part.split('.');
        filters.push([column, op, rest.join('.')]);
      }
      continue;
    }
    const dot = raw.indexOf('.');
    filters.push([key, raw.slice(0, dot), raw.slice(dot + 1)]);
  }
  return filters;
}
function matches(row, [column, op, value]) {
  let field = row[column];
  if (column === 'occurred_at' || column === 'created_at') field = typeof field === 'number' ? field : Date.parse(field);
  const cmp = (column === 'occurred_at' || column === 'created_at') ? Date.parse(value) : value;
  if (op === 'eq') return String(field) === String(value);
  if (op === 'in') return value.slice(1, -1).split(',').includes(String(field));
  if (op === 'gte') return field >= cmp;
  if (op === 'gt') return field > cmp;
  if (op === 'lt') return field < cmp;
  if (op === 'not') return field !== null && field !== undefined;
  return true;
}

function activityRpc(body, records, now) {
  const entities = { devices: ['light', 'fan', 'porch_light'], safety: ['gas', 'fire'], access: ['door'] }[body.p_group];
  const start = Date.parse(body.p_start), end = Math.min(Date.parse(body.p_end), now);
  const summary = [], events = [];
  for (const entity of entities) {
    if (body.p_group === 'access') {
      const rows = records.filter(r => r.kind === 'access' && r.occurred_at >= start && r.occurred_at < end);
      const count = f => rows.filter(f).length;
      summary.push({ entity, observed: rows.length > 0, opened: count(r => r.action === 'opened'),
        rfid_opened: count(r => r.action === 'opened' && r.details.source === 'rfid'),
        app_opened: count(r => r.action === 'opened' && r.details.source === 'app'),
        denied: count(r => r.action === 'denied'), security_alarms: count(r => r.action === 'security_alarm') });
      events.push(...rows.map(r => ({ id: String(r.id), entity, at: new Date(r.occurred_at).toISOString(), action: r.action, details: r.details })));
      continue;
    }
    const rows = records.filter(r => r.entity === entity && r.kind !== 'access' && r.occurred_at >= start - 20000 && r.occurred_at < end);
    let on = 0, coverage = 0, onCount = 0, offCount = 0, alerts = 0;
    rows.forEach((r, i) => {
      const next = rows[i + 1]?.occurred_at ?? end;
      const s = Math.max(start, r.occurred_at), e = Math.min(next, r.occurred_at + 20000, end);
      if (e > s) { coverage += (e - s) / 1000; if (r.state) on += (e - s) / 1000; }
      if (r.occurred_at >= start && i > 0 && rows[i - 1].state !== r.state) {
        if (body.p_group === 'devices') { events.push({ id: String(r.id), entity, at: new Date(r.occurred_at).toISOString(), action: r.state ? 'on' : 'off' }); r.state ? onCount++ : offCount++; }
        else if (r.state) alerts++;
      }
    });
    summary.push({ entity, observed: coverage > 0, on_count: onCount, off_count: offCount, on_seconds: on, coverage_seconds: coverage, alerts });
  }
  events.sort((a, b) => Date.parse(b.at) - Date.parse(a.at));
  return { summary, events: events.slice(0, 200), event_count: events.length, series: [] };
}

export function fakeSupabase({ dataset = buildDataset(), now, down = false, statsRpc = false, calls = [] } = {}) {
  const respond = (status, body, total) => ({ ok: status < 300, status, json: async () => body,
    headers: { get: name => name === 'content-range' && total !== undefined ? `0-${Math.max(0, total - 1)}/${total}` : null } });
  return async (url, options = {}) => {
    if (down) throw new Error('network down');
    const parsed = new URL(url);
    const path = parsed.pathname.replace('/rest/v1/', '');
    calls.push(path);
    if (path === 'rpc/home_activity_history') return respond(200, activityRpc(JSON.parse(options.body), dataset.records, now));
    if (path === 'rpc/home_sensor_stats' && !statsRpc) return respond(404, { code: 'PGRST202' });
    if (path.startsWith('rpc/')) return respond(404, { code: 'PGRST202' });
    const table = { dht_data: dataset.dht, home_activity_records: dataset.records, mqtt_messages: dataset.messages }[path];
    if (!table) return respond(404, { code: 'PGRST205' });
    const filters = parseFilters(parsed.searchParams).filter(([c]) => !['topic', 'device_id', 'payload->>lux'].includes(c) || c === 'device_id');
    if (path === 'mqtt_messages' && parsed.searchParams.get('topic')) return respond(200, [], 0);
    let rows = table.filter(row => filters.every(f => f[0] === 'device_id' ? true : matches(row, f)));
    const order = parsed.searchParams.get('order') ?? '';
    const column = order.split('.')[0];
    if (column) rows = [...rows].sort((a, b) => {
      const va = typeof a[column] === 'number' ? a[column] : Date.parse(a[column]);
      const vb = typeof b[column] === 'number' ? b[column] : Date.parse(b[column]);
      return order.includes('.desc') ? vb - va || b.id - a.id : va - vb || a.id - b.id;
    });
    const total = rows.length;
    const offset = Number(parsed.searchParams.get('offset') ?? 0), limit = Number(parsed.searchParams.get('limit') ?? 1000);
    rows = rows.slice(offset, offset + limit).map(row => ({ ...row,
      ...(typeof row.occurred_at === 'number' ? { occurred_at: new Date(row.occurred_at).toISOString() } : {}) }));
    return respond(200, rows, total);
  };
}

export function onlineDiagnostics(now, values = {}) {
  return { now, mqtt_connected: true, last_received_at: now - 3000, online: true,
    values: { temp_c: 27.5, hum_pct: 65, lux: 120, light: 'OFF', porch_light: 'ON', fan: 'ON', fan_speed: 255,
      gas: 'NORMAL', fire: 'NORMAL', door_open: false, door_alarm: false, ...values },
    last: {}, sensors: { dht: { status: 'OK' } }, alarms: {} };
}
export function offlineDiagnostics(lastAt, last = {}) {
  return { now: null, mqtt_connected: true, last_received_at: lastAt, online: false,
    values: { temp_c: null, hum_pct: null, lux: null, light: null, porch_light: null, fan: null, fan_speed: null,
      gas: null, fire: null, door_open: null, door_alarm: null }, last, sensors: {}, alarms: {} };
}
