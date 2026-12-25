// AI assistant migration: command log API and server-side sensor statistics (PGlite = real PostgreSQL).
const {PGlite} = await import(process.env.PGLITE_MODULE || '@electric-sql/pglite');
import {readFile} from 'node:fs/promises';
import assert from 'node:assert/strict';
const allInOne = await readFile(new URL('../../SUPABASE_ALL_IN_ONE.sql', import.meta.url), 'utf8');
const migration = await readFile(new URL('../../supabase/migrations/20261219_ai_assistant.sql', import.meta.url), 'utf8');

const db = new PGlite(); await db.waitReady;
await db.exec('create role anon; create role authenticated;');
await db.exec(allInOne);
await db.exec(`insert into public.dht_data(temperature,humidity,device_id,created_at) values
  (28.0,70,'esp32_smarthome_t','2026-12-18T00:00:00+07:00'),
  (31.5,65,'esp32_smarthome_t','2026-12-18T14:05:00+07:00'),
  (25.2,80,'esp32_smarthome_t','2026-12-18T05:10:00+07:00'),
  (99.0,65,'esp32_smarthome_t','2026-12-18T06:00:00+07:00'),
  (30.0,60,'esp32_smarthome_other','2026-12-18T10:00:00+07:00');`);
await db.exec(`insert into public.mqtt_messages(topic,payload,device_id,created_at) values
  ('esp32/bh1750/data','{"device":"esp32_smarthome_t","lux":120.5,"status":"OK"}','esp32_smarthome_t','2026-12-18T09:00:00+07:00'),
  ('esp32/bh1750/data','{"device":"esp32_smarthome_t","status":"FAIL"}','esp32_smarthome_t','2026-12-18T09:01:00+07:00');`);

await db.exec('set role anon');
const stats = async metric => (await db.query(`select public.home_sensor_stats('esp32_smarthome_t',
  '2026-12-18T00:00:00+07:00','2026-12-19T00:00:00+07:00',$1) as s`, [metric])).rows[0].s;
const temp = await stats('temperature');
assert.equal(Number(temp.samples), 3, 'out-of-range 99°C and other devices are excluded');
assert.equal(temp.max, 31.5); assert.equal(temp.min, 25.2);
assert.equal(new Date(temp.max_at).toISOString(), '2026-12-18T07:05:00.000Z');
assert.equal(new Date(temp.min_at).toISOString(), '2026-12-17T22:10:00.000Z');
assert.equal(temp.first_v, 28); assert.equal(temp.last_v, 31.5);
assert.ok(Math.abs(temp.avg - (28 + 31.5 + 25.2) / 3) < 1e-9);
const lux = await stats('lux');
assert.equal(Number(lux.samples), 1); assert.equal(lux.max, 120.5);
const empty = (await db.query(`select public.home_sensor_stats('esp32_smarthome_t','2026-01-01T00:00:00+07:00','2026-01-02T00:00:00+07:00','humidity') as s`)).rows[0].s;
assert.equal(Number(empty.samples), 0);
let rejected = false;
try { await db.query(`select public.home_sensor_stats('esp32_smarthome_t',now(),now()-interval '1 day','temperature')`); } catch { rejected = true; }
assert.ok(rejected, 'invalid range is rejected');

const entry = { request_id: 'req-1', device_id: 'esp32_smarthome_t', source: 'chat', target: 'fan', action: 'on',
  value: { fan_speed: 255 }, previous_state: 'OFF', requested_state: 'ON', status: 'sent',
  created_at: '2026-12-19T13:00:00Z', sent_at: '2026-12-19T13:00:00Z' };
await db.query('select public.home_log_device_command($1)', [JSON.stringify(entry)]);
await db.query('select public.home_log_device_command($1)', [JSON.stringify({ ...entry, status: 'confirmed',
  result_state: 'ON:255', confirmed_at: '2026-12-19T13:00:01Z' })]);
const rows = (await db.query('select * from public.device_command_log')).rows;
assert.equal(rows.length, 1, 'updates by request_id instead of duplicating');
assert.equal(rows[0].status, 'confirmed'); assert.equal(rows[0].previous_state, 'OFF'); assert.equal(rows[0].result_state, 'ON:255');
assert.equal(rows[0].sent_at.toISOString(), '2026-12-19T13:00:00.000Z');
assert.equal(rows[0].confirmed_at.toISOString(), '2026-12-19T13:00:01.000Z');
for (const bad of [{ ...entry, request_id: 'x', status: 'done' }, { ...entry, request_id: 'y', target: 'tv' },
  { ...entry, request_id: 'z', device_id: 'hacker' }]) {
  let failed = false;
  try { await db.query('select public.home_log_device_command($1)', [JSON.stringify(bad)]); } catch { failed = true; }
  assert.ok(failed, 'invalid command entries are rejected: ' + JSON.stringify(bad));
}
let denied = false;
try { await db.exec(`insert into public.device_command_log(request_id,device_id,source,target,action,status) values('d','esp32_smarthome_t','x','fan','on','sent')`); } catch (e) { denied = e.code === '42501'; }
assert.ok(denied, 'anon cannot write the log table directly');
denied = false;
try { await db.exec('delete from public.device_command_log'); } catch (e) { denied = e.code === '42501'; }
assert.ok(denied, 'anon cannot delete command history');
await db.exec('reset role');

// Re-running the migration and the all-in-one file keeps existing rows.
await db.exec(migration);
await db.exec(allInOne);
assert.equal((await db.query('select count(*) as n from public.device_command_log')).rows[0].n, 1);
assert.equal((await db.query('select count(*) as n from public.dht_data')).rows[0].n, 5);
await db.close();
console.log('AI assistant SQL checks passed: command log upsert/validation/RLS, sensor stats with extreme times, lux FAIL filtering, idempotent migration.');
