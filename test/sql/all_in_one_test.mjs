const {PGlite} = await import(process.env.PGLITE_MODULE || '@electric-sql/pglite');
import {readFile} from 'node:fs/promises';
import assert from 'node:assert/strict';
const sql = await readFile(new URL('../../SUPABASE_ALL_IN_ONE.sql',import.meta.url),'utf8');
const telemetry = ['dht_data','mqtt_messages'];

async function roles(db) { await db.exec('create role anon; create role authenticated;'); }
async function counts(db) {
  const result={};
  for(const table of [...telemetry,'home_activity_records']) {
    result[table]=(await db.query(`select count(*) as n from public.${table}`)).rows[0].n;
  }
  return result;
}

const fresh=new PGlite(); await fresh.waitReady; await roles(fresh);
await fresh.exec(sql);
// dht_data, mqtt_messages, home_activity_records + device_command_log (AI assistant command log).
assert.equal((await fresh.query("select count(*) as n from information_schema.tables where table_schema='public'")).rows[0].n,4);
for(const table of telemetry) {
  const columns=(await fresh.query('select column_name from information_schema.columns where table_schema=$1 and table_name=$2',['public',table])).rows.map(x=>x.column_name);
  assert(columns.includes('device_id')); assert(columns.includes('uptime_seconds')); assert(columns.includes('created_at'));
}
await fresh.exec('set role anon');
await fresh.exec(`
  insert into public.dht_data(temperature,humidity,device_id) values(28,80,'esp32_smarthome_setup');
  insert into public.mqtt_messages(device_id,topic,payload) values('esp32_smarthome_setup','esp32/device/state','{"device":"esp32_smarthome_setup","light":"ON","fan":"OFF"}');
`);
for(const table of telemetry) {
  assert.equal((await fresh.query(`select count(*) as n from public.${table}`)).rows[0].n,1);
  let denied=false; try { await fresh.exec(`delete from public.${table}`); } catch(e) { denied=e.code==='42501'; }
  assert(denied,`anon must not delete ${table}`);
}
assert.equal((await fresh.query('select count(*) as n from public.home_activity_records')).rows[0].n,2);
await fresh.exec('reset role');
const first=await counts(fresh);await fresh.exec(sql);assert.deepEqual(await counts(fresh),first);
assert.equal((await fresh.query("select count(*) as n from pg_trigger where tgname='home_activity_mqtt_trigger'")).rows[0].n,1);
await fresh.close();

const legacy=new PGlite();await legacy.waitReady;await roles(legacy);
await legacy.exec(`
  create table public.dht_data(id bigserial primary key,temperature numeric(5,2),humidity numeric(5,2),created_at timestamptz default (now() at time zone 'Asia/Ho_Chi_Minh'));
  insert into public.dht_data(temperature,humidity,created_at) values(27.25,75.5,'2024-02-02T08:00:00+07:00');
  create table public.mqtt_messages(id bigserial primary key,topic text not null,payload jsonb not null,created_at timestamptz default now());
  insert into public.mqtt_messages(topic,payload) values('esp32/device/state','{"device":"esp32_smarthome_legacy","light":"ON"}');
  create table public.admin_users(username text primary key,password_hash text);
  insert into public.admin_users values('existing_user','keep_existing_hash');
  create schema auth;create table auth.users(id text primary key);insert into auth.users values('existing-auth-user');
`);
const archived=['gas_data','flame_data','bh1750_data','device_states','fan_history','light_history','ultrasonic_data'];
for(const table of archived) {
  await legacy.exec(`create table public.${table}(id bigserial primary key, marker text); insert into public.${table}(marker) values('keep-${table}');`);
}
const oldRow=(await legacy.query('select id,temperature,humidity,created_at from public.dht_data')).rows[0];
await legacy.exec(sql);
assert.deepEqual((await legacy.query('select id,temperature,humidity,created_at from public.dht_data')).rows[0],oldRow);
assert.equal((await legacy.query('select count(*) as n from public.home_activity_records')).rows[0].n,1);
assert.equal((await legacy.query("select password_hash from public.admin_users where username='existing_user'")).rows[0].password_hash,'keep_existing_hash');
assert.equal((await legacy.query('select id from auth.users')).rows[0].id,'existing-auth-user');
assert.equal((await legacy.query("select pg_get_expr(d.adbin,d.adrelid) as value from pg_attrdef d join pg_attribute a on a.attrelid=d.adrelid and a.attnum=d.adnum where d.adrelid='public.dht_data'::regclass and a.attname='created_at'")).rows[0].value,'now()');
for(const table of archived) {
  assert.equal((await legacy.query('select to_regclass($1) as t',['public.'+table])).rows[0].t,null);
  assert.equal((await legacy.query(`select marker from iothome_archive.${table}`)).rows[0].marker,'keep-'+table);
}
await legacy.exec('set role anon');let archiveDenied=false;
try{await legacy.exec('select * from iothome_archive.gas_data');}catch(e){archiveDenied=e.code==='42501';}
assert(archiveDenied);await legacy.exec('reset role');
const migrated=await counts(legacy);await legacy.exec(sql);assert.deepEqual(await counts(legacy),migrated);
assert.equal((await legacy.query("select count(*) as n from pg_namespace where nspname like 'iothome_archive%'")).rows[0].n,1);
await legacy.exec("create table public.gas_data(id bigserial primary key,marker text); insert into public.gas_data(marker) values('new-legacy');");
await legacy.exec(sql);
assert.equal((await legacy.query('select marker from iothome_archive.gas_data')).rows[0].marker,'keep-gas_data');
assert.equal((await legacy.query('select marker from iothome_archive_2.gas_data')).rows[0].marker,'new-legacy');
await legacy.close();
console.log('Cleanup SQL checks passed: exactly four active tables (3 telemetry + command log), all seven archived with data intact, repeat run and recreated legacy tables handled, archive access restricted, MQTT triggers and existing accounts preserved.');
