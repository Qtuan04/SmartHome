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
    create role service_role;
    create schema auth;
    create table auth.users (
      raw_user_meta_data jsonb, banned_until timestamptz,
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
    update auth.users set raw_user_meta_data = '{"display_name":"  Minh Anh  ","is_admin":true}'
      where id = '${member}';
  `);
  await db.exec(await sqlFile('SUPABASE_ALL_IN_ONE.sql'));
  const migration = await sqlFile('SUPABASE_ADMIN.sql');
  await db.exec(migration);
  await db.exec(migration);
  await db.query('insert into iothome_admin.members(user_id) values ($1)', [owner]);
  await db.exec(`
    insert into public.mqtt_messages (device_id, topic, payload)
      values ('esp32_smarthome_test', 'esp32/flamesensor/data', '{"fire":"DETECTED","flame_a0":1234,"threshold":1600}');
    insert into public.dht_data (device_id, temperature, humidity)
      values ('esp32_smarthome_test', 29.5, 70);
    set role anon;
  `);
  await assert.rejects(db.query('select public.iothome_is_admin()'), { code: '42501' });
  await assert.rejects(db.query('select public.iothome_admin_events()'), { code: '42501' });
  await assert.rejects(db.query('select public.iothome_admin_audit()'), { code: '42501' });
  await assert.rejects(db.query('select public.iothome_my_homes()'), { code: '42501' });

  await db.exec(`set role authenticated; set request.jwt.claim.sub = '${member}'`);
  assert.equal(await scalar('select public.iothome_is_admin() as value'), false);
  await assert.rejects(db.query('select public.iothome_admin_dashboard()'), { code: '42501' });
  await assert.rejects(db.query("select public.iothome_admin_service('{}')"), {code:'42501'});
  await assert.rejects(db.query('select public.iothome_admin_days(30)'), {code:'42501'});
  await assert.rejects(db.query('select public.iothome_admin_accounts()'), { code: '42501' });
  await assert.rejects(db.query("select public.iothome_admin_accounts('', 0, 'admin')"), { code: '42501' });
  await assert.rejects(db.query('select public.iothome_admin_homes()'), { code: '42501' });
  await assert.rejects(db.query("select public.iothome_admin_apply_home(null,'test','lock')"), { code: '42501' });
  await assert.rejects(db.query('select public.iothome_admin_events()'), { code: '42501' });
  await assert.rejects(db.query("select public.iothome_admin_device('esp32_smarthome_test')"), { code: '42501' });
  await assert.rejects(db.query("select public.iothome_admin_acknowledge(1, 'Checked')"), { code: '42501' });
  await assert.rejects(db.query('select public.iothome_admin_audit()'), { code: '42501' });
  await assert.rejects(db.query('select * from iothome_admin.operations_log'), { code: '42501' });
  await assert.rejects(db.query("select public.iothome_admin_save_home(null, 'member', '{}', '{}')"), { code: '42501' });
  await assert.rejects(db.query('select public.iothome_admin_set_role($1, true)', [member]), { code: '42501' });
  await assert.rejects(db.query('select * from iothome_admin.members'), { code: '42501' });

  await db.exec(`set request.jwt.claim.sub = '${owner}'`);
  const dashboard = await scalar('select public.iothome_admin_dashboard() as value');
  assert.equal(dashboard.operations.jobs.length, 0);
  assert.equal((await scalar('select public.iothome_admin_days(7) as value')).days.length, 7);
  const service = request => scalar('select public.iothome_admin_service($1) as value', [JSON.stringify(request)]);
  const sensors = {action:'sensors',device:'esp32_smarthome_test',topics:['esp32/dht22/data']};
  await service(sensors);
  const configured = await scalar('select public.iothome_admin_dashboard() as value');
  assert.deepEqual(configured.devices.find(n=>n.device_id===sensors.device).sensor_topics,sensors.topics);
  await assert.rejects(service({...sensors,topics:['other']}),{code:'22023'});
  await service({...sensors,topics:[]});
  const plan = {action:'plan', device:'esp32_smarthome_test', reason:'check', technician:'admin', due:'2099-01-01'};
  const {id} = await service(plan);
  await assert.rejects(service(plan), {code:'22023'});
  await service({action:'start', id});
  assert.ok((await service({action:'list'})).jobs[0].started_at);
  await service({action:'finish', id, result:'verified'});
  await assert.rejects(service({action:'finish', id, result:'again'}), {code:'22023'});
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
  assert.equal(directory.device_count, 5);
  assert.equal(directory.nodes.length, 2);
  const home = directory.homes[0];
  assert.equal(home.login, 'tuannee2');
  assert.equal(home.device_count, 5);
  assert.deepEqual(directory.nodes.find(n => n.home_id === home.id).entities.sort(),
    ['dht22', 'door', 'fan', 'fire', 'light']);
  assert.deepEqual(home.members, ['member']);
  assert.deepEqual(home.nodes, ['esp32_smarthome_test']);
  await db.exec(`begin;
    reset role;
    insert into public.mqtt_messages (device_id, topic, payload) values
      ('esp32_smarthome_test','esp32/dht22/data','{"temp_c":29,"hum_pct":70}'),
      ('esp32_smarthome_test','esp32/bh1750/data','{"status":"FAIL"}');
    set role authenticated;`);
  assert.equal((await homes()).homes[0].device_count, 5);
  await db.exec(`reset role;
    insert into public.mqtt_messages (device_id, topic, payload) values
      ('esp32_smarthome_test','esp32/bh1750/data','{"lux":0}'),
      ('esp32_smarthome_test','esp32/bh1750/data','{"lux":20}');
    set role authenticated;`);
  assert.equal((await homes()).homes[0].device_count, 6);
  await db.exec('rollback');
  assert.equal(home.revision.length, 32);
  await db.exec('begin');
  await db.query("select public.iothome_admin_apply_home($1, $2, 'update', 'tuannee2', '{}', '{esp32_smarthome_test}')",
    [home.id, home.revision]);
  const afterEdit = (await homes()).homes[0];
  assert.notEqual(afterEdit.revision, home.revision);
  assert.deepEqual(afterEdit.members, []);
  await db.exec(`set request.jwt.claim.sub = '${member}'`);
  assert.deepEqual(await scalar('select public.iothome_my_homes() as value'), []);
  await db.exec(`set request.jwt.claim.sub = '${owner}'`);
  await db.exec('savepoint stale_session');
  await assert.rejects(db.query("select public.iothome_admin_apply_home($1, $2, 'delete')",
    [home.id, home.revision]), { code: '40001' });
  await db.exec('rollback to stale_session');
  assert.equal((await homes()).homes[0].revision, afterEdit.revision);
  await db.query("select public.iothome_admin_apply_home($1, $2, 'lock')", [home.id, afterEdit.revision]);
  assert.equal((await homes()).homes[0].locked, true);
  await db.exec('rollback');
  await db.exec('begin');
  await db.exec(`
    reset role;
    update auth.users set email = 'private@example.invalid' where id = '${pending}';
    set role authenticated;
  `);
  await db.query('select public.iothome_admin_save_home($1, $2, $3, $4)', [
    home.id, 'tuannee2', ['member', 'private@example.invalid'], ['esp32_smarthome_test'],
  ]);
  await db.query("select public.iothome_admin_save_home(null, 'member', '{}', '{esp32_smarthome_other}')");
  const myHomes = () => scalar('select public.iothome_my_homes() as value');
  assert.equal((await myHomes())[0].is_owner, true);
  await db.exec(`set request.jwt.claim.sub = '${pending}'`);
  assert.deepEqual(await myHomes(), [{
    name: 'Nhà của tuannee2', is_owner: false, locked: false,
    members: [
      { name: 'tuannee2', is_owner: true, is_self: false },
      { name: 'member', is_owner: false, is_self: false },
      { name: null, is_owner: false, is_self: true },
    ],
    nodes: ['esp32_smarthome_test'],
  }]);
  await db.exec("set request.jwt.claim.sub = ''");
  await assert.rejects(myHomes(), { code: '42501' });
  await db.exec('rollback');
  const scoped = await scalar('select public.iothome_admin_dashboard($1) as value', [home.id]);
  assert.deepEqual(scoped.devices.map(device => device.device_id), ['esp32_smarthome_test']);
  assert.equal(scoped.messages_today, 1);
  assert.equal(scoped.accounts_total, 2);
  assert.equal(scoped.house_daily.length, 30);
  for (const row of [...scoped.hourly, ...scoped.house_daily]) {
    for (const metric of ['messages', 'gas', 'fire', 'light', 'porch_light', 'fan', 'door']) {
      assert(Number.isInteger(row[metric]) && row[metric] >= 0, metric);
    }
  }
  assert.equal(scoped.house_daily.reduce((total, row) => total + row.messages, 0), 2);
  assert(scoped.house_daily.every((row, index, rows) =>
    index === 0 || rows[index - 1].bucket < row.bucket));
  const scopedAccounts = await scalar("select public.iothome_admin_accounts('member') as value");
  assert.deepEqual(scopedAccounts.rows[0].homes, [{ login: 'tuannee2', locked: false, is_owner: false }]);
  const named = await scalar("select public.iothome_admin_accounts('MINH anh', 0) as value");
  assert.equal(named.total, 1);
  assert.equal(named.rows[0].display_name, 'Minh Anh');
  assert.equal(named.rows[0].is_admin, false);
  assert.equal(named.rows[0].login, 'member');
  const noHome = await scalar("select public.iothome_admin_accounts('', 0, 'unassigned') as value");
  assert.deepEqual(noHome.counts, { all: 3, user: 2, admin: 1, pending: 1, unassigned: 1, banned: 0 });
  assert.deepEqual(noHome.rows.map(row => row.id), [pending]);
  assert.equal((await scalar("select public.iothome_admin_accounts('Minh', 0, 'admin') as value")).total, 0);
  await assert.rejects(db.query("select public.iothome_admin_accounts('', 0, 'unknown')"), { code: '22023' });
  const diagnostics = await scalar("select public.iothome_admin_device('esp32_smarthome_test', $1) as value", [home.id]);
  assert.equal(diagnostics.home_login, 'tuannee2');
  assert.equal(diagnostics.channels.length, 7);
  assert.equal(diagnostics.channels.find(row => row.topic === 'esp32/door/event').last_seen, null);
  assert.equal(diagnostics.states.find(row => row.entity === 'fire').state, true);
  await assert.rejects(db.query("select public.iothome_admin_device('esp32_smarthome_other', $1)", [home.id]), { code: '22023' });
  const scopedEvents = await scalar('select public.iothome_admin_events(p_home_id => $1) as value', [home.id]);
  assert(scopedEvents.rows.length > 0);
  assert(scopedEvents.rows.every(row => row.device_id === 'esp32_smarthome_test'));
  const recentSafety = await scalar(
    "select public.iothome_admin_events(p_home_id => $1, p_kind => 'safety', p_hours => 24) as value", [home.id]
  );
  assert.equal(recentSafety.rows.length, 1);
  assert.equal(recentSafety.rows[0].value, 1234);
  assert.equal(recentSafety.rows[0].threshold, 1600);
  const recentStates = await scalar(
    "select public.iothome_admin_events(p_home_id => $1, p_kind => 'state', p_hours => 24) as value", [home.id]
  );
  assert.deepEqual(recentStates.rows, []);
  await db.exec(`
    begin;
    reset role;
    insert into public.mqtt_messages (device_id, topic, payload, created_at) values
      ('esp32_smarthome_test', 'esp32/device/state',
        '{"light":"ON","fan":"OFF","door_open":true,"door_alarm":true,"porch_auto":false,"rfid_last_uid":"PRIVATE_ID"}', now()),
      ('esp32_smarthome_test', 'esp32/bh1750/data', '{"lux":82.5,"status":"OK"}', now()),
      ('esp32_smarthome_test', 'esp32/device/state', '{"light":"OFF","door_alarm":false}', now()+interval '1 day');
    set role authenticated;
  `);
  const current = await scalar('select public.iothome_admin_dashboard($1) as value', [home.id]);
  const snapshot = current.devices[0];
  assert.equal(snapshot.states.find(row => row.entity === 'light').state, true);
  assert.equal(snapshot.states.find(row => row.entity === 'door').state, true);
  const state = snapshot.channels.find(row => row.topic === 'esp32/device/state');
  assert.equal(state.door_alarm, true);
  assert.equal(state.porch_auto, false);
  assert.equal(snapshot.channels.find(row => row.topic === 'esp32/bh1750/data').lux, 82.5);
  assert(!JSON.stringify(current).includes('PRIVATE_ID'));
  assert.equal(current.events.find(event => event.kind === 'safety').threshold, 1600);
  const lights = await scalar("select public.iothome_admin_events(p_home_id=>$1, p_kind=>'state.light') as value", [home.id]);
  assert.deepEqual(lights.rows.map(row => row.state), [true, false]);
  const gas = await scalar("select public.iothome_admin_events(p_kind=>'safety.gas') as value");
  assert.deepEqual(gas.rows, []);
  await db.exec('rollback');
  await assert.rejects(db.query("select public.iothome_admin_events(p_kind=>'safety.light')"), { code: '22023' });
  const olderStates = await scalar(
    "select public.iothome_admin_events(p_home_id => $1, p_kind => 'state', p_hours => 720) as value", [home.id]
  );
  assert.equal(olderStates.rows.length, 3);
  await assert.rejects(db.query("select public.iothome_admin_save_home(null, 'member', '{}', '{esp32_smarthome_test}')"), { code: '22023' });
  assert.equal((await homes()).homes.length, 1);
  const changeHome = (action) => db.query('select public.iothome_admin_change_home($1, $2)', [home.id, action]);
  await changeHome('lock');
  await changeHome('lock');
  assert.equal((await homes()).homes[0].locked, true);
  await assert.rejects(db.query('select public.iothome_admin_dashboard($1)', [home.id]), { code: '22023' });
  await assert.rejects(db.query('select public.iothome_admin_events(p_home_id => $1)', [home.id]), { code: '22023' });
  await assert.rejects(db.query("select public.iothome_admin_save_home($1, 'tuannee2', '{}', '{}')", [home.id]), { code: '22023' });
  await changeHome('unlock');
  assert.equal((await homes()).homes[0].locked, false);
  await db.query("select public.iothome_admin_save_home($1, 'member', '{member}', '{esp32_smarthome_test}')", [home.id]);
  await db.query("select public.iothome_admin_save_home($1, 'member', '{}', '{esp32_smarthome_test}')", [home.id]);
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
  const houseAudit = await scalar("select public.iothome_admin_audit(p_group => 'home') as value");
  assert.equal(houseAudit.total, 5);
  assert.equal(houseAudit.rows.filter(row => row.action === 'lock').length, 1);
  const edit = houseAudit.rows.find(row => row.action === 'update');
  assert.equal(edit.details.before.owner, 'tuannee2');
  assert.equal(edit.details.after.owner, 'member');
  assert.equal(edit.details.after.id, home.id);
  assert.equal(houseAudit.rows[0].details.after, null);
  assert.equal((await scalar("select public.iothome_admin_audit('member', 'role') as value")).total, 2);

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
  assert.equal(initial.device_count, 5);
  assert.deepEqual(initial.homes[0].nodes, ['esp32_smarthome_test']);
  await db.query("select public.iothome_admin_change_home($1, 'delete')", [initial.homes[0].id]);
  await db.exec(migration);
  assert.equal((await homes()).homes.length, 0);

  await db.exec(`
    insert into public.mqtt_messages(device_id, topic, payload, created_at)
      values ('esp32_smarthome_archived', 'esp32/sys/status', '{}', now() - interval '10 days');
    insert into public.mqtt_messages(device_id, topic, payload)
      values ('esp32_smarthome_test', 'esp32/dht22/data', '{"status":"FAIL"}');
    insert into public.home_activity_records(device_id, event_key, kind, entity, state, occurred_at)
      select 'esp32_smarthome_archived', 'recent:' || sample, 'state', 'fan', true, now() - interval '10 minutes'
      from generate_series(1, 52) sample;
    set role authenticated;
  `);
  const fleet = await scalar('select public.iothome_admin_dashboard() as value');
  assert(fleet.devices.some(device => device.device_id === 'esp32_smarthome_archived'));
  const device = await scalar("select public.iothome_admin_device('esp32_smarthome_test') as value");
  assert.equal(device.channels.find(row => row.topic === 'esp32/dht22/data').status, 'FAIL');
  const page1 = await scalar("select public.iothome_admin_events(p_search => 'archived', p_kind => 'state') as value");
  const page2 = await scalar("select public.iothome_admin_events(p_search => 'archived', p_kind => 'state', p_before_at => $1, p_before_id => $2) as value", [page1.next.at, page1.next.id]);
  const page3 = await scalar("select public.iothome_admin_events(p_search => 'archived', p_kind => 'state', p_before_at => $1, p_before_id => $2) as value", [page2.next.at, page2.next.id]);
  assert.deepEqual([page1.rows.length, page2.rows.length, page3.rows.length], [25, 25, 2]);
  assert.equal(new Set([...page1.rows, ...page2.rows, ...page3.rows].map(row => row.id)).size, 52);
  assert.equal(page3.next, null);
  assert.equal((await scalar("select public.iothome_admin_events(p_alerts_only => true) as value")).rows.length, 1);
  await assert.rejects(db.query('select public.iothome_admin_events(p_before_id => 22)'), { code: '22023' });

  const fireWarning = async (state) => {
    await db.exec('reset role');
    await db.query(`
      insert into public.mqtt_messages (device_id, topic, payload)
      values ('esp32_smarthome_test', 'esp32/flamesensor/data', jsonb_build_object('fire', $1::text))
    `, [state]);
    await db.exec('set role authenticated');
  };
  const fireSignal = async () => (await scalar('select public.iothome_admin_dashboard() as value'))
    .safety_signals.find(signal => signal.device_id === 'esp32_smarthome_test' && signal.entity === 'fire');
  const firstWarning = (await fireSignal()).alert_id;
  await fireWarning('DETECTED');
  assert.equal((await fireSignal()).alert_id, firstWarning);
  await assert.rejects(db.query("select public.iothome_admin_acknowledge($1, ' ')", [firstWarning]), { code: '22023' });
  await assert.rejects(db.query("select public.iothome_admin_acknowledge($1, 'Checked', $2)", [firstWarning, home.id]), { code: '22023' });
  await db.query("select public.iothome_admin_acknowledge($1, 'Checked the model')", [firstWarning]);
  await assert.rejects(service({action:'resolve',event:firstWarning,result:'test'}),{code:'22023'});
  await assert.rejects(db.query("select public.iothome_admin_acknowledge($1, 'Second note')", [firstWarning]), { code: '40001' });
  assert.equal((await fireSignal()).note, 'Checked the model');
  assert.equal((await fireSignal()).state, true);
  const safetyAudit = await scalar("select public.iothome_admin_audit(p_group => 'safety') as value");
  assert.equal(safetyAudit.total, 1);
  assert.equal(safetyAudit.rows[0].details.event_id, firstWarning);
  await db.exec(`
    reset role;
    insert into public.mqtt_messages (device_id, topic, payload, created_at)
      values ('esp32_smarthome_test', 'esp32/flamesensor/data', '{"fire":"DETECTED"}', now() - interval '1 hour');
    set role authenticated;
  `);
  const lateWarning = await fireSignal();
  assert.notEqual(lateWarning.alert_id, firstWarning);
  assert.equal(lateWarning.note, 'Checked the model');
  await assert.rejects(db.query("select public.iothome_admin_acknowledge($1, 'Repeated note')", [lateWarning.alert_id]), { code: '40001' });
  assert.equal((await scalar("select public.iothome_admin_audit(p_group => 'safety') as value")).total, 1);
  await fireWarning('NORMAL');
  assert.equal((await fireSignal()).alert_id, null);
  await assert.rejects(db.query("select public.iothome_admin_acknowledge($1, 'Checked')", [firstWarning]), { code: '22023' });
  await fireWarning('DETECTED');
  assert.notEqual((await fireSignal()).alert_id, firstWarning);
  assert.equal((await fireSignal()).acknowledged_at, null);
  const shortEpisode = (await fireSignal()).alert_id;
  await fireWarning('NORMAL');
  const closed = async () => (await scalar('select public.iothome_admin_dashboard() as value')).closed_pending;
  assert.ok((await closed()).some(e => e.alert_id === shortEpisode && e.ended_at));
  await assert.rejects(db.query("select public.iothome_admin_acknowledge($1, 'Wrong home', $2)", [shortEpisode, home.id]), { code: '22023' });
  await fireWarning('DETECTED');
  const subsequent = (await fireSignal()).alert_id;
  await db.query("select public.iothome_admin_acknowledge($1, 'Later episode first')", [subsequent]);
  assert.ok((await closed()).some(e => e.alert_id === shortEpisode));
  await db.query("select public.iothome_admin_acknowledge($1, 'Reviewed after recovery')", [shortEpisode]);
  await assert.rejects(db.query("select public.iothome_admin_acknowledge($1, 'Retry')", [shortEpisode]), { code: '40001' });
  assert.ok(!(await closed()).some(e => e.alert_id === shortEpisode));
  assert.equal((await scalar("select public.iothome_admin_audit(p_group => 'safety') as value")).total, 3);
  const awaiting = async () => (await scalar('select public.iothome_admin_dashboard() as value')).awaiting_resolution;
  assert.ok((await awaiting()).some(e=>e.alert_id===shortEpisode));
  await assert.rejects(service({action:'resolve',event:shortEpisode,home:home.id,result:'test'}),{code:'22023'});
  await service({action:'resolve',event:shortEpisode,result:'checked'});
  assert.ok(!(await awaiting()).some(e=>e.alert_id===shortEpisode));
  assert.equal((await scalar("select public.iothome_admin_audit(p_group => 'maintenance') as value")).total,3);
// Use actual RPCs and a local Auth double. No live account or credentials.
  const { handler } = await import('../../supabase/functions/admin-accounts/handler.mjs');
  const demo='00000000-0000-0000-0000-000000000005';
  await assert.rejects(db.query("select public.iothome_account_finish(1,true,null)"),{code:'42501'});
  await db.exec('reset role');
  await db.query("select public.iothome_admin_save_home(null, 'member', '{}', '{esp32_smarthome_test}')");
  const house=(await homes()).homes[0].id;
  let actor=owner, mutations=0, secret='';
  const serve=handler('https://local.invalid','server-key',async (url,opts)=>{
    const path=new URL(url).pathname;
    const p=opts.body && JSON.parse(opts.body);
    if(path==='/auth/v1/user'){
      assert.equal(opts.headers.authorization,'Bearer local-user');
      return Response.json({id:actor});
    }
    assert.equal(opts.headers.authorization,'Bearer server-key');
    if(path.startsWith('/rest/v1/rpc/')){
      assert(!('password' in p));
      await db.exec('set role service_role');
      try {
        const data=path.endsWith('_begin')
          ?await scalar('select public.iothome_account_begin($1,$2,$3,$4,$5,$6) as value',
            [p.p_actor,p.p_target,p.p_login,p.p_action,p.p_home,p.p_admin])
          :await scalar('select public.iothome_account_finish($1,$2,$3) as value',[p.p_ticket,p.p_ok,p.p_created]);
        return Response.json(data);
      } catch(error){return Response.json({message:error.message},{status:400});}
      finally {await db.exec('reset role');}
    }
    mutations++;
    if(opts.method==='POST'){
      assert.equal(p.email,'demo@iothome.invalid');
      if(secret) return Response.json({error_code:'email_exists'},{status:422});
      await db.query('insert into auth.users(id,email,email_confirmed_at,raw_user_meta_data) values ($1,$2,now(),$3)',[demo,p.email,p.user_metadata]);
      secret=p.password;
    }else{
      assert.equal(path,'/auth/v1/admin/users/'+demo);
      if(opts.method==='DELETE') await db.query('delete from auth.users where id=$1',[demo]);
      else if(p.user_metadata) await db.query('update auth.users set raw_user_meta_data=$1 where id=$2',[p.user_metadata,demo]);
      else if(p.password) secret=p.password;
      else await db.query("update auth.users set banned_until=case when $1='none' then null else now()+interval '1 year' end where id=$2",[p.ban_duration,demo]);
    }
    return Response.json({id:demo});
  });
  const request=async body=>(await (await serve(new Request('https://local.invalid/',{
    method:'POST',headers:{authorization:'Bearer local-user'},body:JSON.stringify(body)
  }))).json()).code;
  const create={action:'create',login:'demo',name:'Demo',home:house,password:'Example123!'};
  const change=(action,extra={})=>request({action,id:demo,login:'demo',...extra});
  actor=member;
  assert.equal(await request(create),'denied');
  actor=owner;
  assert.equal(await change('delete',{id:owner,login:'tuannee2'}),'denied');
  assert.equal(await change('delete',{id:member,login:'member'}),'owner');
  assert.equal(await change('reset',{password:'short'}),'invalid');
  assert.equal(mutations,0);
  assert.equal(await request(create),'done');
  assert.equal(await request(create),'duplicate');
  assert.equal(secret,create.password);
  await db.exec("set request.jwt.claim.sub = '"+demo+"'");
  assert.deepEqual((await myHomes())[0].nodes,['esp32_smarthome_test']);
  assert.equal(await change('edit',{name:'Lan'}),'done');
  assert.equal(await change('reset',{password:'Example456!'}),'done');
  assert.equal(secret,'Example456!');
  assert.equal(await change('lock'),'done');
  await assert.rejects(myHomes(),{code:'42501'});
  await db.exec("set request.jwt.claim.sub = '"+owner+"'");
  const profile=(await scalar("select public.iothome_admin_accounts('demo',0) as value")).rows[0];
  assert.equal(profile.banned,true);
  assert.equal((await scalar("select public.iothome_admin_accounts('',0,'banned') as value")).total,1);
  assert.equal(profile.display_name,'Lan');
  await assert.rejects(db.query('select public.iothome_admin_set_role($1,true)',[demo]),{code:'22023'});
  assert.equal(await change('unlock'),'done');
  await db.query('select public.iothome_admin_set_role($1,true)',[demo]);
  assert.equal(await change('delete'),'protected');
  await assert.rejects(db.query('delete from auth.users where id=$1',[demo]),{code:'23503'});
  await db.query('select public.iothome_admin_set_role($1,false)',[demo]);
  assert.equal(await change('delete'),'done');
  assert.equal(await scalar('select count(*)::int as value from iothome_admin.home_members where user_id=$1',[demo]),0);
  const accountAudit=await scalar("select public.iothome_admin_audit('demo','account') as value");
  assert.equal(accountAudit.total,7);
  assert(!JSON.stringify(accountAudit).includes('Example'));
  assert(accountAudit.rows.some(row=>row.details.status==='failed'));
  await db.exec("insert into auth.users(id,email) values(gen_random_uuid(),'restore_test@iothome.invalid')");
  const backup = {login:'restore_test', locked:true, members:[], nodes:[]};
  await assert.rejects(service({action:'restore',homes:[backup,backup]}),{code:'23505'});
  assert.equal((await service({action:'restore',homes:[backup]})).restored,1);
  const restored = await scalar('select public.iothome_admin_homes() as value');
  assert.equal(restored.homes.find(row=>row.login==='restore_test').locked,true);
  assert.equal(restored.profiles_ready,true);
  const restoredHouse=restored.homes.find(row=>row.login==='restore_test');
  await db.query("select public.iothome_admin_change_home($1,'unlock')",[restoredHouse.id]);
  const readHouse=async()=> (await homes()).homes.find(h=>h.id===restoredHouse.id);
  const saveProfile={action:'house',operation:'save',house:restoredHouse.id,revision:(await readHouse()).revision,
    login:'restore_test',members:[],nodes:[],profile:{name:'Nhà vườn',area:'Huế'}};
  await service(saveProfile);
  assert.deepEqual((await readHouse()).profile,saveProfile.profile);
  await assert.rejects(service(saveProfile),{code:'40001'});
  const lockHouse={action:'house',operation:'lock',house:restoredHouse.id,revision:(await readHouse()).revision};
  await assert.rejects(service(lockHouse),{code:'22023'});
  await service({...lockHouse,reason:'Kiểm tra',until:'2099-01-01T00:00:00Z'});
  assert.equal((await readHouse()).locked,true);
  assert.equal((await readHouse()).history[0].reason,'Kiểm tra');
  await db.query("update iothome_admin.homes set lock_until=now()-interval '1 second' where id=$1",[restoredHouse.id]);
  assert.equal((await readHouse()).locked,false);
  const boardProfile={action:'device_profile',device:'esp32_smarthome_test',label:'Bếp',location:'Tầng 1'};
  await service(boardProfile);
  await assert.rejects(service(boardProfile),{code:'40001'});
  const boardData=(await scalar('select public.iothome_admin_dashboard() as value')).devices.find(n=>n.device_id===boardProfile.device);
  assert.equal(boardData.label,'Bếp');
  assert.equal(boardData.location,'Tầng 1');
  await service({...boardProfile,revision:boardData.profile_revision,label:'Phòng khách'});
  const original=(await homes()).homes.find(h=>h.nodes.includes(boardProfile.device));
  const move={action:'move_device',device:boardProfile.device,source:original.id,source_revision:original.revision,destination:restoredHouse.id,destination_revision:(await readHouse()).revision};
  await assert.rejects(service({...move,destination_revision:'old'}),{code:'40001'});
  await service({...lockHouse,revision:move.destination_revision,reason:'Khóa thử'});
  await assert.rejects(service(move),{code:'22023'});
  await db.query("select public.iothome_admin_change_home($1,'unlock')",[restoredHouse.id]);
  await service({...move,destination_revision:(await readHouse()).revision});
  assert.deepEqual((await readHouse()).nodes,[move.device]);
  await service({...move,source:restoredHouse.id,source_revision:(await readHouse()).revision,destination:null});
  assert.deepEqual((await readHouse()).nodes,[]);
  console.log('Admin migration, dashboard, role access and audit passed');
} finally {
  await db.close();
}
