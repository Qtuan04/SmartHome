import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const owner = '00000000-0000-0000-0000-000000000001';
const member = '00000000-0000-0000-0000-000000000002';
const pending = '00000000-0000-0000-0000-000000000003';
const scalar = async (sql, params) => (await db.query(sql, params)).rows[0].value;
const sqlFile = (name) => readFile(new URL('../../' + name, import.meta.url), 'utf8');

try {
  await db.exec(`
    create role anon;
    create role authenticated;
    create schema auth;
    create table auth.users (
      id uuid primary key, email text, email_confirmed_at timestamptz,
      created_at timestamptz default now(), last_sign_in_at timestamptz
    );
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
    $$;
    insert into auth.users(id, email, email_confirmed_at) values
      ('${owner}', 'tuannee2@iothome.invalid', now()),
      ('${member}', 'member@iothome.invalid', now()),
      ('${pending}', 'pending@iothome.invalid', null);
  `);
  await db.exec(await sqlFile('SUPABASE_ALL_IN_ONE.sql'));
  const migration = await sqlFile('SUPABASE_ADMIN.sql');
  await db.exec(migration);
  await db.exec(migration);
  await db.query('insert into iothome_admin.members(user_id) values ($1)', [owner]);
  await db.exec(`
    insert into public.mqtt_messages (device_id, topic, payload)
      values ('esp32_smarthome_test', 'esp32/flamesensor/data', '{"fire":"DETECTED"}');
    insert into public.dht_data (device_id, temperature, humidity)
      values ('esp32_smarthome_test', 29.5, 70);
    set role anon;
  `);
  await assert.rejects(db.query('select public.iothome_is_admin()'), { code: '42501' });

  await db.exec(`set role authenticated; set request.jwt.claim.sub = '${member}'`);
  assert.equal(await scalar('select public.iothome_is_admin() as value'), false);
  await assert.rejects(db.query('select public.iothome_admin_dashboard()'), { code: '42501' });
  await assert.rejects(db.query('select public.iothome_admin_accounts()'), { code: '42501' });
  await assert.rejects(db.query('select public.iothome_admin_homes()'), { code: '42501' });
  await assert.rejects(db.query("select public.iothome_admin_save_home(null, 'member', '{}', '{}')"), { code: '42501' });
  await assert.rejects(db.query('select public.iothome_admin_set_role($1, true)', [member]), { code: '42501' });
  await assert.rejects(db.query('select * from iothome_admin.members'), { code: '42501' });

  await db.exec(`set request.jwt.claim.sub = '${owner}'`);
  const dashboard = await scalar('select public.iothome_admin_dashboard() as value');
  assert.equal(dashboard.accounts_total, 3);
  assert.equal(dashboard.safety_today, 1);
  assert.equal(dashboard.hourly.length, 24);
  assert.equal(dashboard.hourly.reduce((sum, hour) => sum + hour.messages, 0), 1);
  assert.equal(dashboard.hourly.reduce((sum, hour) => sum + hour.alerts, 0), 1);
  assert.equal(dashboard.safety_signals[0].entity, 'fire');
  assert.equal(dashboard.safety_signals[0].state, true);
  assert.equal(dashboard.devices[0].climate.temperature, 29.5);
  assert.equal(dashboard.devices[0].device_id, 'esp32_smarthome_test');
  await db.exec(`
    reset role;
    insert into public.mqtt_messages (device_id, topic, payload, created_at)
    values ('esp32_smarthome_test', 'esp32/device/state',
      '{"light":"off","fan":"on","door_open":false}', now() - interval '10 days');
    insert into public.mqtt_messages (device_id, topic, payload)
    values ('esp32_smarthome_other', 'esp32/sys/status', '{}');
    set role authenticated;
  `);
  const homes = () => scalar('select public.iothome_admin_homes() as value');
  await db.query("select public.iothome_admin_save_home(null, 'tuannee2', '{member}', '{esp32_smarthome_test}')");
  const directory = await homes();
  assert.equal(directory.device_count, 4);
  assert.equal(directory.nodes.length, 2);
  const home = directory.homes[0];
  assert.equal(home.login, 'tuannee2');
  assert.equal(home.device_count, 4);
  assert.deepEqual(home.members, ['member']);
  assert.deepEqual(home.nodes, ['esp32_smarthome_test']);
  const scoped = await scalar('select public.iothome_admin_dashboard($1) as value', [home.id]);
  assert.deepEqual(scoped.devices.map(device => device.device_id), ['esp32_smarthome_test']);
  assert.equal(scoped.messages_today, 1);
  assert.equal(scoped.accounts_total, 2);
  await assert.rejects(db.query("select public.iothome_admin_save_home(null, 'member', '{}', '{esp32_smarthome_test}')"), { code: '22023' });
  assert.equal((await homes()).homes.length, 1);
  const changeHome = (action) => db.query('select public.iothome_admin_change_home($1, $2)', [home.id, action]);
  await changeHome('lock');
  assert.equal((await homes()).homes[0].locked, true);
  await assert.rejects(db.query('select public.iothome_admin_dashboard($1)', [home.id]), { code: '22023' });
  await assert.rejects(db.query("select public.iothome_admin_save_home($1, 'tuannee2', '{}', '{}')", [home.id]), { code: '22023' });
  await changeHome('unlock');
  assert.equal((await homes()).homes[0].locked, false);
  await db.query("select public.iothome_admin_save_home($1, 'member', '{member}', '{esp32_smarthome_test}')", [home.id]);
  assert.equal((await homes()).homes[0].login, 'member');
  assert.deepEqual((await homes()).homes[0].members, []);
  await changeHome('delete');
  assert.deepEqual((await homes()).homes, []);
  assert.equal((await homes()).nodes[0].home_id, null);
  const accounts = await scalar("select public.iothome_admin_accounts('member', 0) as value");
  assert.equal(accounts.total, 1);
  assert.equal(accounts.rows[0].login, 'member');
  await assert.rejects(db.query('select public.iothome_admin_set_role($1, false)', [owner]), { code: '22023' });
  await assert.rejects(db.query('select public.iothome_admin_set_role($1, true)', [pending]), { code: '22023' });
  await db.query('select public.iothome_admin_set_role($1, true)', [member]);
  await db.query('select public.iothome_admin_set_role($1, true)', [member]);

  await db.exec(`set request.jwt.claim.sub = '${member}'`);
  assert.equal(await scalar('select public.iothome_is_admin() as value'), true);
  await db.exec(`set request.jwt.claim.sub = '${owner}'`);
  await db.query('select public.iothome_admin_set_role($1, false)', [member]);
  await db.exec(`set request.jwt.claim.sub = '${member}'`);
  await assert.rejects(db.query('select public.iothome_admin_dashboard()'), { code: '42501' });

  await db.exec(`set request.jwt.claim.sub = '${owner}'`);
  const audit = (await scalar('select public.iothome_admin_dashboard() as value')).audit;
  assert.equal(audit.length, 2);
  assert.equal(audit[0].actor, 'tuannee2');
  assert.equal(audit[0].target, 'member');
  assert.equal(audit[0].is_admin, false);

  await db.exec('reset role');
  assert.equal(await scalar('select count(*)::int as value from iothome_admin.role_changes'), 2);
  await db.exec(`
    delete from public.mqtt_messages where device_id = 'esp32_smarthome_other';
    insert into auth.users(id, email) values
      ('00000000-0000-0000-0000-000000000004', 'tuannee@iothome.invalid');
  `);
  await db.query("select public.iothome_admin_save_home(null, 'tuannee2', '{tuannee,member}', '{esp32_smarthome_test}')");
  const oldHome = (await homes()).homes[0];
  await db.exec(migration);
  await db.exec(migration);
  const initial = await homes();
  assert.equal(initial.homes[0].id, oldHome.id);
  assert.deepEqual(initial.homes[0].members, ['member']);
  await db.exec(`set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-000000000004'`);
  assert.equal(await scalar('select public.iothome_is_admin() as value'), false);
  await db.exec(`reset role; set request.jwt.claim.sub = '${owner}'`);
  assert.equal(await scalar('select public.iothome_is_admin() as value'), true);
  assert.equal(initial.homes.length, 1);
  assert.equal(initial.homes[0].login, 'tuannee');
  assert.equal(initial.device_count, 6);
  assert.deepEqual(initial.homes[0].nodes, ['esp32_smarthome_test']);
  await db.query("select public.iothome_admin_change_home($1, 'delete')", [initial.homes[0].id]);
  await db.exec(migration);
  assert.equal((await homes()).homes.length, 0);
  console.log('Admin migration, dashboard, role access and audit passed');
} finally {
  await db.close();
}
