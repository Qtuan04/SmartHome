-- Run this entire file, including the readiness query at the end.
begin;

create schema if not exists iothome_admin;
revoke all on schema iothome_admin from public, anon, authenticated;

create table if not exists iothome_admin.members (
  user_id uuid primary key references auth.users (id) on delete cascade,
  granted_at timestamptz not null default now()
);

create table if not exists iothome_admin.role_changes (
  id bigint generated always as identity primary key,
  actor_id uuid not null,
  target_id uuid not null,
  is_admin boolean not null,
  changed_at timestamptz not null default now()
);

create table if not exists iothome_admin.operations_log (
  id bigint generated always as identity primary key,
  actor_id uuid not null,
  action text not null check (action in ('create', 'update', 'lock', 'unlock', 'delete', 'acknowledge')),
  target text not null,
  details jsonb not null,
  occurred_at timestamptz not null default now()
);

alter table iothome_admin.operations_log drop constraint if exists operations_log_action_check;
alter table iothome_admin.operations_log add constraint operations_log_action_check
  check (action in ('create','update','lock','unlock','delete','acknowledge','resolve','plan','start','finish','cancel','device_profile'));

create table if not exists iothome_admin.alert_reviews (
  event_id bigint primary key references public.home_activity_records(id) on delete cascade,
  actor_id uuid not null,
  note text not null check (char_length(note) between 1 and 240),
  acknowledged_at timestamptz not null default now()
);

create or replace function public.iothome_is_admin()
returns boolean
language sql stable security definer
set search_path = pg_catalog
as $$
  select exists (
    select 1 from iothome_admin.members m join auth.users u on u.id=m.user_id
    where m.user_id = auth.uid() and coalesce(u.banned_until, '-infinity') <= now()
  );
$$;

-- Return only the fields shown by Smart Home. Raw device payloads may contain
-- RFID identifiers and other private metadata.
create or replace function iothome_admin.last_states(p_device_id text)
returns jsonb language sql stable set search_path = pg_catalog
as $$
  select coalesce(jsonb_agg(to_jsonb(sample) order by sample.entity), '[]'::jsonb)
  from (values ('light','state'), ('porch_light','state'), ('fan','state'),
    ('door','state'), ('gas','safety'), ('fire','safety')) as expected(entity,kind)
  cross join lateral (
    select e.entity, e.kind, e.state, e.value, e.occurred_at
    from public.home_activity_records e
    where e.device_id = p_device_id and e.entity = expected.entity
      and e.kind = expected.kind and e.kind in ('state','safety') and e.occurred_at <= now()
    order by e.occurred_at desc, e.id desc limit 1
  ) sample;
$$;

create or replace function iothome_admin.last_channels(p_device_id text)
returns jsonb language sql stable set search_path = pg_catalog
as $$
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
    'topic', expected.topic, 'uptime_seconds', sample.uptime_seconds,
    'firmware', case when expected.topic='esp32/sys/status'
      then left(sample.payload->>'firmware', 100) end,
    'status', case when expected.topic in ('esp32/dht22/data', 'esp32/bh1750/data')
      and sample.payload->>'status' in ('OK', 'FAIL') then sample.payload->>'status' end,
    'rssi', case when expected.topic = 'esp32/sys/status'
      and jsonb_typeof(sample.payload->'rssi') = 'number' then sample.payload->'rssi' end,
    'lux', case when expected.topic = 'esp32/bh1750/data'
      and sample.payload->>'status' = 'OK' and jsonb_typeof(sample.payload->'lux') = 'number'
      then sample.payload->'lux' end,
    'porch_auto', case when expected.topic = 'esp32/device/state'
      and jsonb_typeof(sample.payload->'porch_auto') = 'boolean' then sample.payload->'porch_auto' end,
    'door_alarm', case when expected.topic = 'esp32/device/state'
      and jsonb_typeof(sample.payload->'door_alarm') = 'boolean' then sample.payload->'door_alarm' end
  )) || jsonb_build_object('last_seen', sample.created_at) order by expected.position)
  from unnest(array['esp32/sys/status', 'esp32/device/state', 'esp32/dht22/data',
    'esp32/bh1750/data', 'esp32/mqsensor/data', 'esp32/flamesensor/data', 'esp32/door/event'])
    with ordinality as expected(topic, position)
  left join lateral (
    select m.created_at, m.uptime_seconds, m.payload from public.mqtt_messages m
    where m.device_id = p_device_id and m.topic = expected.topic and m.created_at <= now()
    order by m.created_at desc, m.id desc limit 1
  ) sample on true;
$$;

-- Recover ended episodes from recent stored telemetry (30 days, up to 200 episodes),
-- including events received out of order, enriched with peak sensor reading and threshold.
drop function if exists iothome_admin.closed_safety_episodes(text[]);
create or replace function iothome_admin.closed_safety_episodes(p_nodes text[])
returns table(device_id text, entity text, alert_id text, started_at timestamptz,
  ended_at timestamptz, occurred_at timestamptz, peak_value double precision,
  threshold jsonb, sample_count integer)
language sql stable set search_path = pg_catalog
as $$
  with samples as (
    select e.id, e.device_id, e.entity, e.state, e.occurred_at, lag(e.state) over (
      partition by e.device_id, e.entity order by e.occurred_at, e.id
    ) as previous
    from public.home_activity_records e
    where e.kind = 'safety' and e.entity in ('gas','fire') and e.state is not null
      and e.occurred_at >= now() - interval '30 days'
      and e.occurred_at <= now() and (p_nodes is null or e.device_id = any(p_nodes))
  ), transitions as (
    select s.device_id, s.entity, s.id, s.state, s.occurred_at,
      lead(s.occurred_at) over sequence as ended_at,
      lead(s.id) over sequence as end_id
    from samples s where s.previous is distinct from s.state
    window sequence as (partition by s.device_id, s.entity order by s.occurred_at, s.id)
  ), pending as (
    select t.device_id, t.entity, t.id, t.occurred_at, t.ended_at, t.end_id
    from transitions t
    where t.state and t.ended_at is not null and not exists (
      select 1 from iothome_admin.alert_reviews r join public.home_activity_records e on e.id = r.event_id
      where e.device_id = t.device_id and e.entity = t.entity
        and (e.occurred_at,e.id) >= (t.occurred_at,t.id)
        and (e.occurred_at,e.id) < (t.ended_at,t.end_id)
    )
    order by t.ended_at desc, t.id desc
    limit 200
  )
  select p.device_id, p.entity, p.id::text, p.occurred_at, p.ended_at, p.ended_at,
    stats.peak_value, stats.threshold, stats.sample_count
  from pending p
  left join lateral (
    select
      case when p.entity = 'fire' then min(e.value) else max(e.value) end as peak_value,
      (array_agg(e.details->'threshold' order by e.occurred_at desc, e.id desc)
        filter (where jsonb_typeof(e.details->'threshold') = 'number'))[1] as threshold,
      count(*)::integer as sample_count
    from public.home_activity_records e
    where e.device_id = p.device_id and e.entity = p.entity and e.kind = 'safety'
      and e.state is true
      and (e.occurred_at, e.id) >= (p.occurred_at, p.id)
      and (e.occurred_at, e.id) < (p.ended_at, p.end_id)
  ) stats on true;
$$;
revoke all on function iothome_admin.closed_safety_episodes(text[]) from public, anon, authenticated;

create table if not exists iothome_admin.resolutions(
  event_id bigint primary key references iothome_admin.alert_reviews(event_id) on delete cascade,
  actor_id uuid not null, result text not null, resolved_at timestamptz not null default now()
);
alter table iothome_admin.resolutions enable row level security;

drop view if exists iothome_admin.awaiting_resolution;
create or replace view iothome_admin.awaiting_resolution as
select r.event_id::text alert_id,e.device_id,e.entity,e.occurred_at started_at,
  cleared.occurred_at ended_at, cleared.occurred_at, r.acknowledged_at,r.note,
  coalesce(
    case when lower(coalesce(a.email,'')) ~ '^[a-z0-9_]{3,32}@iothome[.]invalid$'
      then split_part(lower(a.email),'@',1)
      else nullif(lower(a.email),'') end,
    r.actor_id::text
  ) acknowledged_by,
  e.value,
  case when jsonb_typeof(e.details->'threshold') = 'number' then e.details->'threshold' end as threshold
from iothome_admin.alert_reviews r
join public.home_activity_records e on e.id=r.event_id
left join auth.users a on a.id=r.actor_id
cross join lateral (
  select s.occurred_at from public.home_activity_records s
  where s.device_id=e.device_id and s.entity=e.entity and s.kind='safety'
    and s.state is false and (s.occurred_at,s.id)>(e.occurred_at,e.id) and s.occurred_at<=now()
  order by s.occurred_at,s.id limit 1
) cleared
where not exists(select from iothome_admin.resolutions d where d.event_id=r.event_id);

create table if not exists iothome_admin.sensor_profiles(
  device_id text primary key, topics text[] not null,
  changed_by uuid not null, changed_at timestamptz not null default now()
);
alter table iothome_admin.sensor_profiles enable row level security;

create table if not exists iothome_admin.device_profiles (
  device_id text primary key,
  label text not null check(length(label)<=80),
  location text not null check(length(location)<=120),
  revision uuid not null default gen_random_uuid()
);
alter table iothome_admin.device_profiles enable row level security;
revoke all on iothome_admin.device_profiles from public,anon,authenticated;

create or replace function public.iothome_admin_dashboard(p_home_id uuid)
returns jsonb
language plpgsql stable security definer
set search_path = pg_catalog
as $$
declare
  node_ids text[];
  member_ids uuid[];
begin
  if not public.iothome_is_admin() then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;

  if p_home_id is not null then
    select array(
      select hm.user_id from iothome_admin.home_members hm where hm.home_id = h.id
      union select h.owner_id
    ) into member_ids
    from iothome_admin.homes h where h.id = p_home_id and not (h.locked and (h.lock_until is null or h.lock_until>now()));
    if not found then
      raise exception 'Home is locked or missing' using errcode = '22023';
    end if;
    node_ids := array(
      select device_id from iothome_admin.home_nodes where home_id = p_home_id
    );
  end if;

  return (
    with node_rows as materialized (
      select n.device_id, n.home_id, n.home_login, received.last_seen,
        true as device_profiles_ready, dp.label, dp.location, dp.revision as profile_revision,
        h.profile->>'name' as home_name,
        (select j.due_at from iothome_admin.maintenance j where j.device_id=n.device_id and j.finished_at is null) as maintenance_due,
        (select topics from iothome_admin.sensor_profiles p where p.device_id=n.device_id) as sensor_topics,
        (select started_at from iothome_admin.maintenance j where j.device_id=n.device_id
          and j.finished_at is null) as servicing_since,
        iothome_admin.last_states(n.device_id) as states,
        iothome_admin.last_channels(n.device_id) as channels,
        (select count(*) from public.mqtt_messages m where m.device_id = n.device_id
          and m.created_at between now() - interval '24 hours' and now()) as messages_today,
        (select jsonb_build_object(
          'temperature', c.temperature, 'humidity', c.humidity, 'recorded_at', c.created_at
        ) from public.dht_data c where c.device_id = n.device_id and c.created_at <= now()
          order by c.created_at desc nulls last, c.id desc limit 1) as climate
      from iothome_admin.known_nodes n
      left join iothome_admin.device_profiles dp on dp.device_id=n.device_id
      left join iothome_admin.homes h on h.id=n.home_id
      left join lateral (
        select m.created_at as last_seen from public.mqtt_messages m
        where m.device_id = n.device_id and m.created_at <= now()
        order by m.created_at desc limit 1
      ) received on true
      where node_ids is null or n.device_id = any(node_ids)
    ), signals as materialized (
      select s.*, r.acknowledged_at,
        coalesce(a.login, r.actor_id::text) as acknowledged_by, r.note
      from node_rows n
      cross join lateral iothome_admin.safety_for_device(n.device_id) s
      left join lateral iothome_admin.alert_review_for_episode(
        s.device_id, s.entity, s.started_at, s.alert_id::bigint
      ) r on true
      left join iothome_admin.home_logins a on a.id = r.actor_id
    )
    select jsonb_build_object(
    'generated_at', now(),
    'operations', case when p_home_id is null then iothome_admin.operations_summary() end,
    'recent_admin',case when p_home_id is null then (
      select coalesce(jsonb_agg(jsonb_build_object('action',r->>'action','target',r->>'target',
        'occurred_at',r->>'changed_at','category',r->>'category','actor',r->>'actor',
        'status',r->'details'->>'status') order by r->>'changed_at' desc),'[]')
      from (select r from jsonb_array_elements(public.iothome_admin_audit('', '', 0)->'rows') r limit 8) a
    ) end,
    'alert_review_ready', true,
    'safety_batch_ready', true,
    'awaiting_resolution',(select coalesce(jsonb_agg(to_jsonb(t) order by ended_at desc),'[]')
      from iothome_admin.awaiting_resolution t where node_ids is null or t.device_id=any(node_ids)),
    'inventory_complete', true,
    'entity_filters', true,
    'messages_today', (
      select count(*) from public.mqtt_messages
      where created_at between now() - interval '24 hours' and now()
        and (node_ids is null or device_id = any(node_ids))
    ),
    'safety_today', (
      select count(*) from public.home_activity_records
      where kind = 'safety' and state is true
        and (node_ids is null or device_id = any(node_ids))
        and occurred_at between now() - interval '24 hours' and now()
    ),
    'accounts_total', (select count(*) from auth.users where member_ids is null or id = any(member_ids)),
    'admins_total', (select count(*) from iothome_admin.members where member_ids is null or user_id = any(member_ids)),
    'house_daily', case when p_home_id is not null then (
      with bounds as (
        select (now() at time zone 'Asia/Ho_Chi_Minh')::date as today
      ), samples as (
        select (created_at at time zone 'Asia/Ho_Chi_Minh')::date as day,
          count(*) as messages
        from public.mqtt_messages, bounds
        where device_id = any(node_ids)
          and created_at >= ((today - 29)::timestamp at time zone 'Asia/Ho_Chi_Minh')
          and created_at <= now()
        group by 1
      ), activity as (
        select (occurred_at at time zone 'Asia/Ho_Chi_Minh')::date as day,
          count(*) filter (where kind = 'safety' and state is true) as alerts,
          count(*) filter (where kind = 'safety' and entity = 'gas' and state is true) as gas,
          count(*) filter (where kind = 'safety' and entity = 'fire' and state is true) as fire,
          count(*) filter (where kind = 'state' and entity = 'light' and state is true) as light,
          count(*) filter (where kind = 'state' and entity = 'porch_light' and state is true) as porch_light,
          count(*) filter (where kind = 'state' and entity = 'fan' and state is true) as fan,
          count(*) filter (where kind = 'state' and entity = 'door' and state is true) as door,
          count(*) filter (where kind = 'access') as access,
          count(*) filter (where kind = 'state') as changes
        from public.home_activity_records, bounds
        where device_id = any(node_ids)
          and occurred_at >= ((today - 29)::timestamp at time zone 'Asia/Ho_Chi_Minh')
          and occurred_at <= now()
        group by 1
      ), climate as (
        select (created_at at time zone 'Asia/Ho_Chi_Minh')::date as day,
          avg(temperature) as temperature, avg(humidity) as humidity
        from public.dht_data, bounds
        where device_id = any(node_ids)
          and created_at >= ((today - 29)::timestamp at time zone 'Asia/Ho_Chi_Minh')
          and created_at <= now()
        group by 1
      )
      select jsonb_agg(jsonb_build_object(
        'bucket', b.today - offset_days.n, 'messages', coalesce(s.messages, 0),
        'alerts', coalesce(a.alerts, 0), 'access', coalesce(a.access, 0),
        'gas', coalesce(a.gas, 0), 'fire', coalesce(a.fire, 0),
        'light', coalesce(a.light, 0), 'porch_light', coalesce(a.porch_light, 0),
        'fan', coalesce(a.fan, 0), 'door', coalesce(a.door, 0),
        'changes', coalesce(a.changes, 0), 'temperature', c.temperature, 'humidity', c.humidity
      ) order by offset_days.n desc)
      from bounds b cross join generate_series(0, 29) as offset_days(n)
      left join samples s on s.day = b.today - offset_days.n
      left join activity a on a.day = b.today - offset_days.n
      left join climate c on c.day = b.today - offset_days.n
    ) end,
    'hourly', (
      with hours as (
        select generate_series(
          date_trunc('hour', now()) - interval '23 hours',
          date_trunc('hour', now()), interval '1 hour'
        ) as bucket
      ),
      traffic as (
        select date_trunc('hour', created_at) as bucket, count(*) as messages
        from public.mqtt_messages
        where created_at >= date_trunc('hour', now()) - interval '23 hours'
          and created_at <= now()
          and (node_ids is null or device_id = any(node_ids))
        group by 1
      ),
      activity as (
        select date_trunc('hour', occurred_at) as bucket,
          count(*) filter (where kind = 'safety' and state is true) as alerts,
          count(*) filter (where kind = 'safety' and entity = 'gas' and state is true) as gas,
          count(*) filter (where kind = 'safety' and entity = 'fire' and state is true) as fire,
          count(*) filter (where kind = 'state' and entity = 'light' and state is true) as light,
          count(*) filter (where kind = 'state' and entity = 'porch_light' and state is true) as porch_light,
          count(*) filter (where kind = 'state' and entity = 'fan' and state is true) as fan,
          count(*) filter (where kind = 'state' and entity = 'door' and state is true) as door,
          count(*) filter (where kind = 'access') as access,
          count(*) filter (where kind = 'state') as changes
        from public.home_activity_records
        where ((node_ids is null and kind = 'safety' and state is true)
          or (node_ids is not null and device_id = any(node_ids)))
          and occurred_at >= date_trunc('hour', now()) - interval '23 hours'
          and occurred_at <= now()
        group by 1
      ), climate as (
        select date_trunc('hour', created_at) as bucket,
          avg(temperature) as temperature, avg(humidity) as humidity
        from public.dht_data
        where node_ids is not null and device_id = any(node_ids)
          and created_at >= date_trunc('hour', now()) - interval '23 hours'
          and created_at <= now()
        group by 1
      )
      select jsonb_agg(jsonb_build_object(
        'bucket', h.bucket, 'messages', coalesce(t.messages, 0),
        'alerts', coalesce(a.alerts, 0), 'access', coalesce(a.access, 0),
        'gas', coalesce(a.gas, 0), 'fire', coalesce(a.fire, 0),
        'light', coalesce(a.light, 0), 'porch_light', coalesce(a.porch_light, 0),
        'fan', coalesce(a.fan, 0), 'door', coalesce(a.door, 0),
        'changes', coalesce(a.changes, 0), 'temperature', c.temperature, 'humidity', c.humidity
      ) order by h.bucket)
      from hours h left join traffic t using (bucket)
      left join activity a using (bucket) left join climate c using (bucket)
    ),
    'closed_pending', (select coalesce(jsonb_agg(to_jsonb(c) order by ended_at desc), '[]'::jsonb)
      from iothome_admin.closed_safety_episodes(node_ids) c),
    'safety_signals', (
      select coalesce(jsonb_agg(to_jsonb(s) order by occurred_at desc, device_id, entity), '[]'::jsonb)
      from signals s
    ),
    'audit', (
      select coalesce(jsonb_agg(to_jsonb(change) order by changed_at desc, id desc), '[]'::jsonb)
      from (
        select r.id, r.changed_at, r.is_admin,
          coalesce(split_part(nullif(a.email, ''), '@', 1), r.actor_id::text) as actor,
          coalesce(split_part(nullif(t.email, ''), '@', 1), r.target_id::text) as target
        from iothome_admin.role_changes r
        left join auth.users a on a.id = r.actor_id
        left join auth.users t on t.id = r.target_id
        where member_ids is null
        order by r.changed_at desc, r.id desc
        limit 50
      ) as change
    ),
    'devices', (
      select coalesce(jsonb_agg(to_jsonb(n) order by last_seen desc nulls last, device_id), '[]'::jsonb)
      from node_rows n
    ),
    'events', (
      select coalesce(jsonb_agg(to_jsonb(event) order by occurred_at desc, id::bigint desc), '[]'::jsonb)
      from (
        select id::text as id, device_id, kind, entity, state, action, value, occurred_at,
          details->>'source' as source,
          case when jsonb_typeof(details->'threshold') = 'number' then details->'threshold' end as threshold
        from public.home_activity_records
        where occurred_at <= now() and (node_ids is null or device_id = any(node_ids))
        order by occurred_at desc, home_activity_records.id desc
        limit 100
      ) as event
    )
  ));
end;
$$;

create or replace function public.iothome_admin_dashboard()
returns jsonb
language sql stable
set search_path = pg_catalog
as $$
  select public.iothome_admin_dashboard(null::uuid);
$$;

create or replace function public.iothome_admin_accounts(
  p_search text, p_offset integer, p_filter text
)
returns jsonb
language plpgsql stable security definer
set search_path = pg_catalog
as $$
declare
  term text := left(lower(btrim(coalesce(p_search, ''))), 100);
begin
  if not public.iothome_is_admin() then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;

  if p_filter is null or p_filter not in ('all', 'admin', 'user', 'pending', 'unassigned', 'banned') then
    raise exception 'Bộ lọc tài khoản không hợp lệ.' using errcode = '22023';
  end if;

  return (
    with accounts as (
      select u.id,
        not exists (select 1 from iothome_admin.homes h where h.owner_id = u.id)
          and not exists (select 1 from iothome_admin.home_members hm where hm.user_id = u.id)
          as unassigned,
        case when lower(coalesce(u.email, '')) ~ '^[a-z0-9_]{3,32}@iothome[.]invalid$'
          then split_part(lower(u.email), '@', 1)
          else coalesce(nullif(u.email, ''), u.id::text)
        end as login,
        case when jsonb_typeof(u.raw_user_meta_data->'display_name') = 'string'
          then nullif(left(btrim(u.raw_user_meta_data->>'display_name'), 80), '') end as display_name,
        u.created_at, u.last_sign_in_at, u.email_confirmed_at is not null as confirmed,
        coalesce(u.banned_until > now(), false) as banned,
        m.user_id is not null as is_admin, u.id = auth.uid() as is_self
      from auth.users u left join iothome_admin.members m on m.user_id = u.id
    ),
    searched as materialized (
      select * from accounts where term = '' or strpos(lower(login), term) > 0
        or strpos(lower(display_name), term) > 0
        or id::text = term
    ),
    matches as (
      select * from searched where case p_filter
        when 'admin' then is_admin
        when 'user' then not is_admin
        when 'pending' then not confirmed
        when 'banned' then banned
        when 'unassigned' then unassigned
        else true end
    ),
    page as (
      select * from matches order by created_at desc nulls last, id
      limit 20 offset greatest(coalesce(p_offset, 0), 0)
    )
    select jsonb_build_object(
      'total', (select count(*) from matches),
      'counts', (select jsonb_build_object(
        'all', count(*), 'admin', count(*) filter(where is_admin),
        'user', count(*) filter(where not is_admin), 'pending', count(*) filter(where not confirmed),
        'banned', count(*) filter(where banned),
        'unassigned', count(*) filter(where unassigned)) from searched),
      'rows', (
        select coalesce(jsonb_agg(to_jsonb(p) || jsonb_build_object('homes', (
          select coalesce(jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
            'login', owner.login,
            'name', nullif(btrim(h.profile->>'name'), ''),
            'locked', h.locked and (h.lock_until is null or h.lock_until>now()),
            'is_owner', h.owner_id = p.id
          )) order by owner.login), '[]'::jsonb)
          from iothome_admin.homes h
          join iothome_admin.home_logins owner on owner.id = h.owner_id
          where h.owner_id = p.id or h.id in (
            select hm.home_id from iothome_admin.home_members hm where hm.user_id = p.id
          )
        )) order by p.created_at desc nulls last, p.id), '[]'::jsonb)
        from page p
      )
    )
  );
end;
$$;

create or replace function public.iothome_admin_accounts(
  p_search text default '', p_offset integer default 0
)
returns jsonb language sql stable set search_path = pg_catalog
as $$
  select public.iothome_admin_accounts(p_search, p_offset, 'all');
$$;

create or replace function public.iothome_admin_set_role(p_user_id uuid, p_is_admin boolean)
returns void
language plpgsql security definer
set search_path = pg_catalog
as $$
declare
  actor uuid := auth.uid();
begin
  if not public.iothome_is_admin() then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;

  lock table iothome_admin.members in share row exclusive mode;
  if not exists (select 1 from iothome_admin.members where user_id = actor) then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;
  if p_user_id is null or p_is_admin is null or p_user_id = actor then
    raise exception 'Invalid role change' using errcode = '22023';
  end if;

  if p_is_admin then
    if exists (select 1 from iothome_admin.account_ops where target_id=p_user_id
        and status='pending' and created_at > now()-interval '2 minutes') then
      raise exception 'Thao tác tài khoản đang xử lý. Vui lòng thử lại sau.' using errcode='22023';
    end if;
    perform 1 from auth.users where id = p_user_id
      and email_confirmed_at is not null and coalesce(banned_until, '-infinity') <= now() for update;
    if not found then
      raise exception 'Confirmed account required' using errcode = '22023';
    end if;
    insert into iothome_admin.members (user_id) values (p_user_id) on conflict do nothing;
  else
    delete from iothome_admin.members where user_id = p_user_id;
  end if;

  if found then
    insert into iothome_admin.role_changes (actor_id, target_id, is_admin)
    values (actor, p_user_id, p_is_admin);
  end if;
end;
$$;

create index if not exists iothome_admin_climate_device_idx
  on public.dht_data (device_id, created_at desc nulls last, id desc);
create index if not exists iothome_admin_safety_latest_idx
  on public.home_activity_records (device_id, entity, occurred_at desc, id desc)
  where kind = 'safety';
create index if not exists iothome_admin_mqtt_created_idx
  on public.mqtt_messages (created_at desc);
create index if not exists iothome_admin_activity_occurred_idx
  on public.home_activity_records (occurred_at desc, id desc);
create index if not exists iothome_admin_activity_safety_idx
  on public.home_activity_records (occurred_at desc)
  where kind = 'safety' and state is true;
create index if not exists iothome_admin_safety_normal_idx
  on public.home_activity_records (device_id, entity, occurred_at desc, id desc)
  where kind = 'safety' and state is false;
create index if not exists iothome_admin_safety_warning_idx
  on public.home_activity_records (device_id, entity, occurred_at, id)
  where kind = 'safety' and state is true;
create index if not exists iothome_admin_events_kind_time_idx
  on public.home_activity_records (kind, occurred_at desc, id desc);
create index if not exists iothome_admin_device_entity_time_idx
  on public.home_activity_records (device_id, entity, occurred_at desc, id desc)
  where kind in ('state', 'safety');
create index if not exists iothome_admin_mqtt_channel_idx
  on public.mqtt_messages (device_id, topic, created_at desc, id desc);

revoke all on function public.iothome_is_admin() from public, anon, authenticated;
revoke all on function public.iothome_admin_dashboard() from public, anon, authenticated;
revoke all on function public.iothome_admin_dashboard(uuid) from public, anon, authenticated;
revoke all on function public.iothome_admin_accounts(text, integer) from public, anon, authenticated;
revoke all on function public.iothome_admin_accounts(text, integer, text) from public, anon, authenticated;
revoke all on function public.iothome_admin_set_role(uuid, boolean) from public, anon, authenticated;

grant execute on function public.iothome_is_admin() to authenticated;
grant execute on function public.iothome_admin_dashboard() to authenticated;
grant execute on function public.iothome_admin_dashboard(uuid) to authenticated;
grant execute on function public.iothome_admin_accounts(text, integer) to authenticated;
grant execute on function public.iothome_admin_accounts(text, integer, text) to authenticated;
grant execute on function public.iothome_admin_set_role(uuid, boolean) to authenticated;

create table if not exists iothome_admin.homes (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null unique references auth.users(id) on delete cascade,
  locked boolean not null default false
);

alter table iothome_admin.homes
  add column if not exists profile jsonb not null default '{}',
  add column if not exists lock_reason text,
  add column if not exists lock_until timestamptz,
  add column if not exists created_at timestamptz;
alter table iothome_admin.homes alter column created_at set default now();

create table if not exists iothome_admin.home_members (
  home_id uuid references iothome_admin.homes(id) on delete cascade,
  user_id uuid references auth.users(id) on delete cascade,
  primary key (home_id, user_id)
);

create table if not exists iothome_admin.home_nodes (
  device_id text primary key,
  home_id uuid not null references iothome_admin.homes(id) on delete cascade
);
create index if not exists iothome_admin_member_home_idx
  on iothome_admin.home_members(user_id, home_id);
create index if not exists iothome_admin_home_nodes_idx
  on iothome_admin.home_nodes(home_id, device_id);

create or replace view iothome_admin.home_logins as
  select id, case
    when lower(email) ~ '^[a-z0-9_]{3,32}@iothome[.]invalid$'
      then split_part(lower(email), '@', 1)
    else lower(email)
  end as login
  from auth.users where nullif(email, '') is not null;

create or replace view iothome_admin.known_nodes as
  with ids as (
    select distinct device_id from public.mqtt_messages
      where device_id ~ '^esp32_smarthome_[A-Za-z0-9_-]+$' and created_at <= now()
    union
    select device_id from iothome_admin.home_nodes
  )
  select ids.device_id, hn.home_id, u.login as home_login
  from ids left join iothome_admin.home_nodes hn using (device_id)
  left join iothome_admin.homes h on h.id = hn.home_id
  left join iothome_admin.home_logins u on u.id = h.owner_id;

create or replace function iothome_admin.require_writer()
returns uuid language plpgsql security invoker
set search_path = pg_catalog
as $$
declare
  actor uuid := auth.uid();
begin
  perform 1 from iothome_admin.members where user_id = actor for key share;
  if not found then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;
  return actor;
end;
$$;

drop function if exists iothome_admin.safety_for_device(text);
create or replace function iothome_admin.safety_for_device(p_device_id text)
returns table (
  device_id text, entity text, state boolean, occurred_at timestamptz,
  alert_id text, started_at timestamptz, value double precision,
  threshold jsonb, peak_value double precision
)
language sql stable set search_path = pg_catalog
as $$
  select p_device_id, sensor.entity, last.state, last.occurred_at,
    first_warning.id::text, first_warning.occurred_at, last.value,
    case when jsonb_typeof(last.details->'threshold') = 'number' then last.details->'threshold' end,
    stats.peak_value
  from (values ('gas'), ('fire')) as sensor(entity)
  cross join lateral (
    select e.state, e.occurred_at, e.value, e.details from public.home_activity_records e
    where e.device_id = p_device_id and e.kind = 'safety'
      and e.entity = sensor.entity and e.occurred_at <= now()
    order by e.occurred_at desc, e.id desc limit 1
  ) last
  left join lateral (
    select e.occurred_at, e.id from public.home_activity_records e
    where last.state is true and e.device_id = p_device_id and e.kind = 'safety'
      and e.entity = sensor.entity and e.state is false and e.occurred_at <= now()
    order by e.occurred_at desc, e.id desc limit 1
  ) normal on true
  left join lateral (
    select e.occurred_at, e.id from public.home_activity_records e
    where last.state is true and e.device_id = p_device_id and e.kind = 'safety'
      and e.entity = sensor.entity and e.state is true and e.occurred_at <= now()
      and (e.occurred_at, e.id) >
        (coalesce(normal.occurred_at, '-infinity'::timestamptz), coalesce(normal.id, 0))
    order by e.occurred_at, e.id limit 1
  ) first_warning on true
  left join lateral (
    select case when sensor.entity = 'fire' then min(e.value) else max(e.value) end as peak_value
    from public.home_activity_records e
    where last.state is true and first_warning.id is not null
      and e.device_id = p_device_id and e.kind = 'safety'
      and e.entity = sensor.entity and e.state is true and e.occurred_at <= now()
      and (e.occurred_at, e.id) >= (first_warning.occurred_at, first_warning.id)
  ) stats on true;
$$;

create or replace function iothome_admin.home_snapshot(p_id uuid)
returns jsonb language sql stable set search_path = pg_catalog
as $$
  select jsonb_build_object('id', h.id, 'owner', u.login,'profile',h.profile,'lock_reason',h.lock_reason,'lock_until',h.lock_until, 'locked', h.locked and (h.lock_until is null or h.lock_until>now()),
    'members', array(
      select m.login from iothome_admin.home_members hm
      join iothome_admin.home_logins m on m.id = hm.user_id
      where hm.home_id = h.id order by m.login
    ), 'nodes', array(
      select n.device_id from iothome_admin.home_nodes n
      where n.home_id = h.id order by n.device_id
    ))
  from iothome_admin.homes h left join iothome_admin.home_logins u on u.id = h.owner_id
  where h.id = p_id;
$$;

-- When the bridge stores an older DETECTED sample late, keep the review if its
-- original anchor still falls in the same episode after the most recent NORMAL.
create or replace function iothome_admin.alert_review_for_episode(
  p_device_id text, p_entity text, p_started_at timestamptz, p_event_id bigint
)
returns setof iothome_admin.alert_reviews language sql stable
set search_path = pg_catalog
as $$
  select r.* from iothome_admin.alert_reviews r
  join public.home_activity_records e on e.id = r.event_id
  where p_event_id is not null and e.device_id = p_device_id and e.entity = p_entity
    and (e.occurred_at, e.id) >= (p_started_at, p_event_id)
    and e.occurred_at <= now()
    and not exists (select 1 from public.home_activity_records n
      where n.device_id = p_device_id and n.entity = p_entity and n.kind = 'safety' and n.state is false
        and (n.occurred_at,n.id) > (p_started_at,p_event_id)
        and (n.occurred_at,n.id) < (e.occurred_at,e.id))
  order by r.acknowledged_at, r.event_id limit 1;
$$;

-- Register the existing installation once. Preserve the existing home ID and assignments
-- when correcting the owner of the single-house installation.
create table if not exists iothome_admin.initial_installations (
  login text primary key
);

with initial_owner as (
  select id, login from iothome_admin.home_logins where login = 'tuannee'
), recorded as (
  insert into iothome_admin.initial_installations(login)
  select login from initial_owner
  on conflict do nothing returning login
), corrected as (
  update iothome_admin.homes h
  set owner_id = o.id
  from initial_owner o join recorded using (login), iothome_admin.home_logins previous
  where previous.id = h.owner_id
    and previous.login in ('tuanne', 'tuannee2')
    and (select count(*) from iothome_admin.homes) = 1
  returning h.id, h.owner_id
), removed_duplicate_owner as (
  delete from iothome_admin.home_members m
  using corrected c
  where m.home_id = c.id and m.user_id = c.owner_id
), registered as (
  insert into iothome_admin.homes(owner_id)
  select id from initial_owner join recorded using (login)
  where not exists (select 1 from corrected)
  on conflict do nothing returning id
), existing_nodes as (
  select distinct device_id from public.mqtt_messages
  where device_id ~ '^esp32_smarthome_[A-Za-z0-9_-]+$'
)
insert into iothome_admin.home_nodes(home_id, device_id)
select r.id, n.device_id from registered r cross join existing_nodes n
where (select count(*) from existing_nodes) = 1
on conflict do nothing;

create or replace view iothome_admin.home_inventory as
  select n.device_id, received.last_seen, cardinality(items.entities)::bigint as device_count,
    n.home_id, items.entities
  from iothome_admin.known_nodes n
  cross join lateral (select array(
    select expected.entity from (values
      ('state', 'light'), ('state', 'porch_light'), ('state', 'fan'), ('state', 'door'),
      ('safety', 'gas'), ('safety', 'fire')
    ) as expected(kind, entity)
    where exists (
      select 1 from public.home_activity_records e
      where e.device_id = n.device_id and e.entity = expected.entity and e.kind = expected.kind
        and e.kind in ('state', 'safety') and e.occurred_at <= now()
    )
    union all select 'dht22' where exists (
    select 1 from public.dht_data d
    where d.device_id = n.device_id and d.created_at <= now()
  ) or exists (
    select 1 from public.mqtt_messages m
    where m.device_id = n.device_id and m.topic = 'esp32/dht22/data'
      and m.created_at <= now() and jsonb_typeof(m.payload->'temp_c') = 'number'
      and jsonb_typeof(m.payload->'hum_pct') = 'number'
  )
    union all select 'bh1750' where exists (
    select 1 from public.mqtt_messages m
    where m.device_id = n.device_id and m.topic = 'esp32/bh1750/data'
      and m.created_at <= now() and jsonb_typeof(m.payload->'lux') = 'number'
  )
  ) as entities) items
  left join lateral (
    select m.created_at as last_seen from public.mqtt_messages m
    where m.device_id = n.device_id and m.created_at <= now()
    order by m.created_at desc limit 1
  ) received on true;

create table if not exists iothome_admin.maintenance (
  id uuid primary key default gen_random_uuid(),
  device_id text not null,
  reason text not null,
  technician text not null,
  due_at timestamptz not null,
  created_at timestamptz not null default now(),
  created_by uuid not null,
  started_at timestamptz,
  finished_at timestamptz,
  result text,
  finished_by uuid
);
create unique index if not exists one_open_service on iothome_admin.maintenance(device_id)
  where finished_at is null;

create or replace function iothome_admin.operations_summary()
returns jsonb language sql stable set search_path=pg_catalog as $$
  select jsonb_build_object(
    'houses', (select count(*) from iothome_admin.homes),
    'locked', (select count(*) from iothome_admin.homes where locked and (lock_until is null or lock_until>now())),
    'devices', count(*) filter(where entity in ('light','fan','door','porch_light')),
    'sensors', count(*) filter(where entity in ('gas','fire','bh1750','dht22')),
    'jobs', (select coalesce(jsonb_agg(to_jsonb(j) order by due_at),'[]')
      from iothome_admin.maintenance j where finished_at is null),
    'activity', (select coalesce(jsonb_agg(to_jsonb(a) order by occurred_at desc),'[]')
      from (select action,target,occurred_at from iothome_admin.operations_log
        order by occurred_at desc limit 5) a))
  from iothome_admin.home_inventory i cross join lateral unnest(i.entities) entity
  where i.home_id is not null
$$;
revoke all on function iothome_admin.operations_summary() from public,anon,authenticated;

create or replace function public.iothome_admin_service(p_request jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $$
declare
  actor uuid;
  op text := p_request->>'action';
  device text := p_request->>'device';
  ticket uuid := (p_request->>'id')::uuid;
  due timestamptz := (p_request->>'due')::timestamptz;
  item jsonb;
  restored uuid;
  initial_revision uuid;
  source_home uuid;
  destination uuid;
  previous jsonb;
  target_before jsonb;
begin
  if not public.iothome_is_admin() then raise exception 'Admin required' using errcode='42501'; end if;
  actor := iothome_admin.require_writer();
  if op='device_profile' then
    if not exists(select from iothome_admin.known_nodes where device_id=device)
      or length(trim(p_request->>'label'))>80 or length(trim(p_request->>'location'))>120 then
      raise exception 'Kiểm tra mã, tên và vị trí ESP32.' using errcode='22023';
    end if;
    insert into iothome_admin.device_profiles(device_id,label,location)
      values(device,'','') on conflict do nothing;
    if found and p_request->>'revision' is null then
      select revision into initial_revision from iothome_admin.device_profiles d where d.device_id=device;
    end if;
    select to_jsonb(d) into previous from iothome_admin.device_profiles d where d.device_id=device for update;
    if previous->>'revision' is distinct from coalesce(p_request->>'revision',initial_revision::text) then
      raise exception 'Thông tin ESP32 đã thay đổi. Hãy tải lại.' using errcode='40001';
    end if;
    update iothome_admin.device_profiles d set label=trim(p_request->>'label'),
      location=trim(p_request->>'location'),revision=gen_random_uuid() where d.device_id=device;
    insert into iothome_admin.operations_log(actor_id,action,target,details)
      values(actor,'device_profile',device,jsonb_build_object('before',previous,'after',p_request-'revision'));
    return jsonb_build_object('saved',true);
  elsif op='move_device' then
    source_home:=(p_request->>'source')::uuid;
    destination:=(p_request->>'destination')::uuid;
    perform 1 from iothome_admin.homes where id in (source_home,destination) order by id for update;
    if source_home is null or destination=source_home or not (p_request ? 'destination')
      or not exists(select from iothome_admin.home_nodes where home_id=source_home and device_id=device)
      or (destination is not null and not exists(select from iothome_admin.homes where id=destination))
      or exists(select from iothome_admin.homes where id in (source_home,destination) and locked and (lock_until is null or lock_until>now())) then
      raise exception 'Nhà đã khóa hoặc liên kết ESP32 đã thay đổi.' using errcode='22023';
    end if;
    previous:=iothome_admin.home_snapshot(source_home);
    target_before:=iothome_admin.home_snapshot(destination);
    if md5(previous::text) is distinct from p_request->>'source_revision' or
       (destination is not null and md5(target_before::text) is distinct from p_request->>'destination_revision') then
      raise exception 'Cấu hình nhà đã thay đổi.' using errcode='40001';
    end if;
    delete from iothome_admin.home_nodes where device_id=device and home_id=source_home;
    if destination is not null then
      insert into iothome_admin.home_nodes(device_id,home_id) values(device,destination);
    end if;
    insert into iothome_admin.operations_log(actor_id,action,target,details)
      select actor,'update',v.snapshot->>'owner',jsonb_build_object('before',v.snapshot,'after',iothome_admin.home_snapshot(v.house_id),'device',device)
      from (values(source_home,previous),(destination,target_before)) v(house_id,snapshot) where v.house_id is not null;
    return jsonb_build_object('saved',true);
  elsif op='house' then
    perform public.iothome_admin_house_profile(p_request);
    return jsonb_build_object('saved',true);
  elsif op='sensors' then
    if not exists(select from iothome_admin.known_nodes where device_id=device)
       or jsonb_typeof(p_request->'topics') is distinct from 'array'
       or exists(select from jsonb_array_elements_text(p_request->'topics') t
         where t is null or t not in ('esp32/dht22/data','esp32/bh1750/data','esp32/mqsensor/data','esp32/flamesensor/data'))
    then raise exception 'Cấu hình cảm biến không hợp lệ.' using errcode='22023'; end if;
    insert into iothome_admin.sensor_profiles(device_id,topics,changed_by)
      values(device,array(select distinct jsonb_array_elements_text(p_request->'topics')),actor)
      on conflict(device_id) do update set topics=excluded.topics,changed_by=excluded.changed_by,changed_at=now();
    return jsonb_build_object('saved',true);
  elsif op='resolve' then
    if coalesce(length(trim(p_request->>'result')),0) not between 1 and 240 then
      raise exception 'Nhập kết quả xử lý.' using errcode='22023';
    end if;
    select t.device_id into device from iothome_admin.awaiting_resolution t
      where t.alert_id=p_request->>'event' and (p_request->>'home' is null or exists(
        select from iothome_admin.home_nodes n join iothome_admin.homes h on h.id=n.home_id
        where n.device_id=t.device_id and not (h.locked and (h.lock_until is null or h.lock_until>now())) and h.id=(p_request->>'home')::uuid));
    if not found then raise exception 'Đợt báo chưa kết thúc hoặc đã được xử lý. Hãy làm mới.' using errcode='22023'; end if;
    insert into iothome_admin.resolutions(event_id,actor_id,result)
      values((p_request->>'event')::bigint,actor,trim(p_request->>'result')) on conflict do nothing;
    if not found then
      raise exception 'Đợt báo đã được quản trị viên khác hoàn tất. Hãy làm mới.' using errcode='40001';
    end if;
    insert into iothome_admin.operations_log(actor_id,action,target,details)
      select actor,'resolve',device,jsonb_build_object('event_id',e.id::text,'sensor',e.entity,
        'started_at',e.occurred_at,'note',trim(p_request->>'result'))
      from public.home_activity_records e where e.id=(p_request->>'event')::bigint;
    return jsonb_build_object('resolved',true);
  elsif op='close_safety' then
    if coalesce(length(trim(p_request->>'result')),0) not between 1 and 240
      or jsonb_typeof(p_request->'events') is distinct from 'array'
      or jsonb_array_length(p_request->'events') not between 1 and 200 then
      raise exception 'Nhập kết quả xử lý và chọn ít nhất một đợt đã hết báo.' using errcode='22023';
    end if;
    if p_request->>'home' is not null then
      perform 1 from iothome_admin.homes h
      where h.id=(p_request->>'home')::uuid
        and not (h.locked and (h.lock_until is null or h.lock_until>now())) for share;
      if not found then
        raise exception 'Nhà đã khóa hoặc đã bị xóa.' using errcode='22023';
      end if;
    end if;
    declare
      ev_text text;
      ev_id bigint;
      ev record;
      closed_count int := 0;
      skipped_count int := 0;
      note_text text := trim(p_request->>'result');
      home_uuid uuid := (p_request->>'home')::uuid;
      has_end boolean;
      is_first boolean;
      review_id bigint;
    begin
      for ev_text in select distinct jsonb_array_elements_text(p_request->'events') loop
        if ev_text is null or ev_text !~ '^[0-9]+$' then
          skipped_count := skipped_count + 1;
          continue;
        end if;
        ev_id := ev_text::bigint;
        select e.device_id, e.entity, e.occurred_at into ev
        from public.home_activity_records e
        where e.id = ev_id and e.kind = 'safety' and e.state is true and e.occurred_at <= now()
          and (home_uuid is null or exists (
            select 1 from iothome_admin.home_nodes n where n.home_id = home_uuid and n.device_id = e.device_id
          ));
        if not found then
          skipped_count := skipped_count + 1;
          continue;
        end if;
        perform pg_advisory_xact_lock(hashtextextended(
          'iothome-admin-alert:' || ev.device_id || ':' || ev.entity, 0
        ));
        select exists (
          select 1 from public.home_activity_records s
          where s.device_id = ev.device_id and s.entity = ev.entity and s.kind = 'safety'
            and s.state is false and (s.occurred_at, s.id) > (ev.occurred_at, ev_id) and s.occurred_at <= now()
        ) into has_end;
        if not has_end then
          skipped_count := skipped_count + 1;
          continue;
        end if;
        select r.event_id into review_id from iothome_admin.alert_reviews r where r.event_id = ev_id;
        if review_id is null then
          select not coalesce((
            select prev.state from public.home_activity_records prev
            where prev.device_id = ev.device_id and prev.entity = ev.entity and prev.kind = 'safety'
              and prev.state is not null and (prev.occurred_at, prev.id) < (ev.occurred_at, ev_id)
            order by prev.occurred_at desc, prev.id desc limit 1
          ), false) into is_first;
          if not is_first or exists (
            select 1 from iothome_admin.alert_review_for_episode(ev.device_id, ev.entity, ev.occurred_at, ev_id)
          ) then
            skipped_count := skipped_count + 1;
            continue;
          end if;
          insert into iothome_admin.alert_reviews(event_id, actor_id, note)
            values (ev_id, actor, note_text) on conflict do nothing;
        end if;
        insert into iothome_admin.resolutions(event_id, actor_id, result)
          values (ev_id, actor, note_text) on conflict do nothing;
        if found then
          closed_count := closed_count + 1;
          insert into iothome_admin.operations_log(actor_id, action, target, details)
            values (actor, 'resolve', ev.device_id, jsonb_build_object(
              'event_id', ev_id::text, 'sensor', ev.entity,
              'started_at', ev.occurred_at, 'note', note_text
            ));
        else
          skipped_count := skipped_count + 1;
        end if;
      end loop;
      if closed_count = 0 then
        raise exception 'Các đợt báo đã được xử lý hoặc chưa kết thúc. Hãy làm mới.' using errcode='22023';
      end if;
      return jsonb_build_object('closed', closed_count, 'skipped', skipped_count);
    end;
  elsif op='restore' then
    for item in select value from jsonb_array_elements(p_request->'homes') loop
      if jsonb_typeof(item->'members') is distinct from 'array'
        or jsonb_typeof(item->'nodes') is distinct from 'array'
        or jsonb_typeof(item->'locked') is distinct from 'boolean' then
        raise exception 'Bản sao không hợp lệ.' using errcode='22023';
      end if;
      perform public.iothome_admin_save_home(null,item->>'login',
        array(select jsonb_array_elements_text(item->'members')),
        array(select jsonb_array_elements_text(item->'nodes')));
      if jsonb_typeof(item->'profile')='object' then
        update iothome_admin.homes h set profile=item->'profile' from iothome_admin.home_logins u
          where h.owner_id=u.id and u.login=lower(trim(item->>'login'));
      end if;
      if (item->>'locked')::boolean then
        select h.id into strict restored from iothome_admin.homes h
          join iothome_admin.home_logins u on u.id=h.owner_id where u.login=item->>'login';
        perform public.iothome_admin_change_home(restored,'lock');
        update iothome_admin.homes set lock_reason=item->>'lock_reason',lock_until=(item->>'lock_until')::timestamptz where id=restored;
      end if;
    end loop;
    return jsonb_build_object('restored',jsonb_array_length(p_request->'homes'));
  elsif op='list' then
    return jsonb_build_object('jobs',(select coalesce(jsonb_agg(to_jsonb(j)
      order by finished_at is not null, due_at desc),'[]') from iothome_admin.maintenance j),
      'nodes',(select coalesce(jsonb_agg(jsonb_build_object('device_id',device_id,
        'home_login',home_login,'channels',iothome_admin.last_channels(device_id)) order by device_id),'[]')
        from iothome_admin.known_nodes));
  elsif op='plan' then
    if not exists(select from iothome_admin.known_nodes where device_id=device)
      or due is null or not isfinite(due) or due <= now()
      or coalesce(length(trim(p_request->>'reason')),0) not between 1 and 250
      or coalesce(length(trim(p_request->>'technician')),0) not between 1 and 80 then
      raise exception 'Kiểm tra thiết bị, người phụ trách và thời hạn.' using errcode='22023';
    end if;
    insert into iothome_admin.maintenance(device_id, reason, technician, due_at, created_by)
      values(device,p_request->>'reason',p_request->>'technician',due,actor)
      on conflict do nothing returning id into ticket;
  elsif op='start' then
    update iothome_admin.maintenance set started_at=now()
      where id=ticket and started_at is null and finished_at is null;
  elsif op in ('finish','cancel') and coalesce(length(trim(p_request->>'result')),0) between 1 and 250 then
    update iothome_admin.maintenance set finished_at=now(),finished_by=actor,result=p_request->>'result'
      where id=ticket and finished_at is null and (started_at is not null)=(op='finish');
  else raise exception 'Kiểm tra thao tác và ghi chú.' using errcode='22023';
  end if;
  if not found then raise exception 'Lịch bảo trì đã thay đổi. Hãy tải lại.' using errcode='22023'; end if;
  insert into iothome_admin.operations_log(actor_id,action,target,details)
    select actor,op,j.device_id,to_jsonb(j) from iothome_admin.maintenance j where j.id=ticket;
  return jsonb_build_object('id',ticket);
end $$;
revoke all on function public.iothome_admin_service(jsonb) from public,anon;
grant execute on function public.iothome_admin_service(jsonb) to authenticated;

create or replace function public.iothome_admin_days(p_days int)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $$
declare first_day date := (now() at time zone 'Asia/Ho_Chi_Minh')::date - (p_days-1);
begin
  if not public.iothome_is_admin() then raise exception 'Admin required' using errcode='42501'; end if;
  if p_days is null or p_days not in (7,30) then raise exception 'Invalid range'; end if;
  return (with days as (select first_day+n as d from generate_series(0,p_days-1) n),
  readings as (
    select device_id, created_at,lag(created_at) over(partition by device_id order by created_at) prev
    from public.mqtt_messages where created_at between
      (first_day::timestamp at time zone 'Asia/Ho_Chi_Minh') - interval '2 minutes' and now()
  ), traffic as (
    select (created_at at time zone 'Asia/Ho_Chi_Minh')::date d,count(*) messages,
      count(*) filter(where created_at-prev>interval '2 minutes') gaps from readings group by 1
  ), alarms as (
    select (occurred_at at time zone 'Asia/Ho_Chi_Minh')::date d,count(*) alerts
    from public.home_activity_records where kind='safety' and state is true
      and occurred_at between (first_day::timestamp at time zone 'Asia/Ho_Chi_Minh') and now() group by 1
  ), rows as (
    select d as bucket, coalesce(messages,0) messages,coalesce(alerts,0) alerts,coalesce(gaps,0) gaps,
      (select count(*) from auth.users where (created_at at time zone 'Asia/Ho_Chi_Minh')::date=d) accounts,
      (select count(*) from iothome_admin.operations_log where action='create'
        and (occurred_at at time zone 'Asia/Ho_Chi_Minh')::date=d) houses
    from days left join traffic using(d) left join alarms using(d))
    select jsonb_build_object('days',jsonb_agg(to_jsonb(rows) order by bucket)) from rows);
end $$;
revoke all on function public.iothome_admin_days(int) from public,anon;
grant execute on function public.iothome_admin_days(int) to authenticated;

create or replace function public.iothome_admin_homes()
returns jsonb
language plpgsql stable security definer
set search_path = pg_catalog
as $$
begin
  if not public.iothome_is_admin() then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;

  return (
    with inventory as materialized (
      select i.*,iothome_admin.last_channels(i.device_id) channels,
        iothome_admin.last_states(i.device_id) states,p.topics sensor_topics,
        j.started_at servicing_since,j.due_at,j.technician,
        (select jsonb_build_object('temperature',c.temperature,'humidity',c.humidity,'recorded_at',c.created_at)
          from public.dht_data c where c.device_id=i.device_id and c.created_at<=now()
          order by c.created_at desc,c.id desc limit 1) climate
      from iothome_admin.home_inventory i left join iothome_admin.sensor_profiles p using(device_id)
      left join iothome_admin.maintenance j on j.device_id=i.device_id and j.finished_at is null
    ),
    rows as (
      select h.id, u.login, (h.locked and (h.lock_until is null or h.lock_until>now())) locked,
        h.profile,h.created_at,h.lock_reason,h.lock_until,
        (select coalesce(jsonb_agg(to_jsonb(entry) order by entry.occurred_at desc),'[]')
         from (select o.action,o.occurred_at,a.login actor,o.details->'after'->>'lock_reason' reason
           from iothome_admin.operations_log o left join iothome_admin.home_logins a on a.id=o.actor_id
           where coalesce(o.details->'after'->>'id',o.details->'before'->>'id')=h.id::text
           order by o.occurred_at desc,o.id desc limit 10) entry) history,
        md5(iothome_admin.home_snapshot(h.id)::text) as revision,
        (select coalesce(jsonb_agg(m.login order by m.login), '[]'::jsonb)
          from iothome_admin.home_members hm
          join iothome_admin.home_logins m on m.id = hm.user_id
          where hm.home_id = h.id) as members,
        (select coalesce(jsonb_agg(hn.device_id order by hn.device_id), '[]'::jsonb)
          from iothome_admin.home_nodes hn where hn.home_id = h.id) as nodes,
        (select coalesce(sum(i.device_count), 0) from inventory i
          where i.home_id = h.id) as device_count
      from iothome_admin.homes h join iothome_admin.home_logins u on u.id = h.owner_id
    )
    select jsonb_build_object(
      'includes_environment_sensors', true,'generated_at',now(),'profiles_ready',true,
      'homes', (select coalesce(jsonb_agg(to_jsonb(rows) order by login), '[]'::jsonb) from rows),
      'nodes', (select coalesce(jsonb_agg(to_jsonb(i) order by device_id), '[]'::jsonb) from inventory i),
      'device_count', (select coalesce(sum(device_count), 0) from rows)
        + (select coalesce(sum(device_count), 0) from inventory where home_id is null)
    )
  );
end;
$$;

create or replace function public.iothome_my_homes()
returns jsonb
language plpgsql stable security definer
set search_path = pg_catalog
as $$
declare
  caller uuid := auth.uid();
begin
  if not exists (select 1 from auth.users where id=caller
      and coalesce(banned_until, '-infinity') <= now()) then
    raise exception 'Sign-in required' using errcode = '42501';
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'name', coalesce(nullif(h.profile->>'name',''),case when owner.login ~ '^[a-z0-9_]{3,32}$' then 'Nhà của ' || owner.login
        when h.owner_id = caller then 'Nhà của bạn' else 'Nhà được chia sẻ' end),
      'is_owner', h.owner_id = caller,
      'locked', h.locked and (h.lock_until is null or h.lock_until>now()),
      'members', (
        select jsonb_agg(jsonb_build_object(
          'name', case when u.login ~ '^[a-z0-9_]{3,32}$' then u.login end,
          'is_owner', u.id = h.owner_id,
          'is_self', u.id = caller
        ) order by (u.id = h.owner_id) desc, u.login, u.id)
        from iothome_admin.home_logins u
        where u.id = h.owner_id or exists (
          select 1 from iothome_admin.home_members hm
          where hm.home_id = h.id and hm.user_id = u.id
        )
      ),
      'nodes', (
        select coalesce(jsonb_agg(n.device_id order by n.device_id), '[]'::jsonb)
        from iothome_admin.home_nodes n where n.home_id = h.id
      )
    ) order by (h.owner_id = caller) desc, owner.login, h.id)
    from iothome_admin.homes h
    join iothome_admin.home_logins owner on owner.id = h.owner_id
    where h.owner_id = caller or exists (
      select 1 from iothome_admin.home_members hm
      where hm.home_id = h.id and hm.user_id = caller
    )
  ), '[]'::jsonb);
end;
$$;

create or replace function public.iothome_admin_save_home(
  p_id uuid, p_login text, p_members text[], p_nodes text[]
)
returns void
language plpgsql security definer
set search_path = pg_catalog
as $$
declare
  house uuid := p_id;
  owner uuid;
  actor uuid := iothome_admin.require_writer();
  previous jsonb;
  current_home jsonb;
begin
  if house is not null then
    perform 1 from iothome_admin.homes where id = house and (not locked or lock_until<=now()) for update;
    if not found then
      raise exception 'Nhà đã khóa hoặc đã bị xóa.' using errcode = '22023';
    end if;
    previous := iothome_admin.home_snapshot(house);
  end if;

  select id into owner from iothome_admin.home_logins
  where login = lower(btrim(p_login));
  if owner is null then
    raise exception 'Không tìm thấy tài khoản chủ nhà.' using errcode = '22023';
  end if;

  if house is null then
    insert into iothome_admin.homes(owner_id) values (owner) returning id into house;
  else
    update iothome_admin.homes set owner_id = owner
    where id = house and (not locked or lock_until<=now());
    if not found then
      raise exception 'Nhà đã khóa hoặc đã bị xóa.' using errcode = '22023';
    end if;
  end if;

  if exists (
    select 1 from unnest(p_members) as m(login)
    where not exists (
      select 1 from iothome_admin.home_logins u where u.login = lower(btrim(m.login))
    )
  ) then
    raise exception 'Có tên đăng nhập thành viên chưa tồn tại.' using errcode = '22023';
  end if;

  if exists (
    select 1 from unnest(p_nodes) as n(device_id)
    where not exists (
      select 1 from iothome_admin.home_inventory i
      where i.device_id = n.device_id and (i.home_id is null or i.home_id = house)
    ) and not exists (
      select 1 from iothome_admin.home_nodes hn where hn.home_id = house and hn.device_id = n.device_id
    )
  ) then
    raise exception 'Có ESP32 không khả dụng. Hãy tải lại danh sách.' using errcode = '22023';
  end if;

  delete from iothome_admin.home_members where home_id = house;
  insert into iothome_admin.home_members(home_id, user_id)
  select distinct house, u.id from iothome_admin.home_logins u
  join unnest(p_members) as m(login) on u.login = lower(btrim(m.login))
  where u.id <> owner;

  delete from iothome_admin.home_nodes where home_id = house;
  insert into iothome_admin.home_nodes(home_id, device_id)
  select distinct house, device_id from unnest(p_nodes) as n(device_id);

  current_home := iothome_admin.home_snapshot(house);
  if previous is distinct from current_home then
    insert into iothome_admin.operations_log(actor_id, action, target, details)
    values (actor, case when p_id is null then 'create' else 'update' end,
      current_home->>'owner', jsonb_build_object('before', previous, 'after', current_home));
  end if;
end;
$$;

create or replace function public.iothome_admin_change_home(
  p_id uuid, p_action text
)
returns void
language plpgsql security definer
set search_path = pg_catalog
as $$
declare
  actor uuid := iothome_admin.require_writer();
  previous jsonb;
  current_home jsonb;
begin
  perform 1 from iothome_admin.homes where id = p_id for update;
  if not found then
    raise exception 'Nhà đã bị xóa. Hãy tải lại danh sách.' using errcode = '22023';
  end if;
  previous := iothome_admin.home_snapshot(p_id);
  case p_action
    when 'delete' then delete from iothome_admin.homes where id = p_id;
    when 'lock' then update iothome_admin.homes set locked = true,lock_until=null,lock_reason=null where id = p_id and (not locked or lock_until<=now());
    when 'unlock' then update iothome_admin.homes set locked = false,lock_until=null,lock_reason=null where id = p_id and locked;
    else raise exception 'Invalid home action' using errcode = '22023';
  end case;
  current_home := iothome_admin.home_snapshot(p_id);
  if previous is distinct from current_home then
    insert into iothome_admin.operations_log(actor_id, action, target, details)
    values (actor, p_action, previous->>'owner',
      jsonb_build_object('before', previous, 'after', current_home));
  end if;
end;
$$;

-- Compare the directory snapshot under the same lock used by both writers.
-- Older clients keep using the original RPCs.
create or replace function public.iothome_admin_apply_home(
  p_id uuid, p_revision text, p_action text,
  p_login text default null, p_members text[] default null, p_nodes text[] default null
)
returns void language plpgsql security definer
set search_path = pg_catalog
as $$
begin
  perform iothome_admin.require_writer();
  perform 1 from iothome_admin.homes where id = p_id for update;
  if not found or p_revision is null or
      md5(iothome_admin.home_snapshot(p_id)::text) is distinct from p_revision then
    raise exception 'Cấu hình nhà đã thay đổi. Hãy tải lại danh sách trước khi tiếp tục.'
      using errcode = '40001';
  end if;
  if p_action = 'update' and p_members is not null and p_nodes is not null then
    perform public.iothome_admin_save_home(p_id, p_login, p_members, p_nodes);
  elsif p_action in ('delete', 'lock', 'unlock') then
    perform public.iothome_admin_change_home(p_id, p_action);
  else
    raise exception 'Thao tác nhà không hợp lệ.' using errcode = '22023';
  end if;
end;
$$;

create or replace function public.iothome_admin_house_profile(p jsonb)
returns void language plpgsql security definer set search_path=pg_catalog as $$
declare
  actor uuid := iothome_admin.require_writer();
  target_id uuid := (p->>'house')::uuid;
  owner_login text := lower(trim(p->>'login'));
  previous jsonb;
  current_home jsonb;
  operation text := p->>'operation';
  deadline timestamptz := (p->>'until')::timestamptz;
  metadata jsonb := coalesce(p->'profile','{}');
begin
  if not public.iothome_is_admin() then raise exception 'Admin required' using errcode='42501'; end if;
  if target_id is not null then
    perform 1 from iothome_admin.homes where id=target_id for update;
    previous:=iothome_admin.home_snapshot(target_id);
    if previous is null or md5(previous::text) is distinct from (p->>'revision') then
      raise exception 'Cấu hình nhà đã thay đổi.' using errcode='40001';
    end if;
  end if;
  if operation='lock' and target_id is not null then
    if coalesce(length(trim(p->>'reason')),0) not between 1 and 240
        or deadline<=now() or (previous->>'locked')::boolean then
      raise exception 'Kiểm tra lý do và hạn khóa.' using errcode='22023';
    end if;
    update iothome_admin.homes set locked=true,lock_reason=trim(p->>'reason'),lock_until=deadline where id=target_id;
  elsif operation='save' then
    if jsonb_typeof(metadata)<>'object' or length(metadata::text)>2500
       or jsonb_typeof(p->'members') is distinct from 'array' or jsonb_typeof(p->'nodes') is distinct from 'array' then
      raise exception 'Kiểm tra thông tin nhà.' using errcode='22023';
    end if;
    perform public.iothome_admin_save_home(target_id,owner_login,
      array(select jsonb_array_elements_text(p->'members')),array(select jsonb_array_elements_text(p->'nodes')));
    select h.id into strict target_id from iothome_admin.homes h join iothome_admin.home_logins u on h.owner_id=u.id where u.login=owner_login;
    if metadata=(select profile from iothome_admin.homes where id=target_id) then return; end if;
    previous:=iothome_admin.home_snapshot(target_id);
    update iothome_admin.homes set profile=metadata where id=target_id;
    operation:='update';
  else raise exception 'Thao tác nhà không hợp lệ.' using errcode='22023';
  end if;
  current_home:=iothome_admin.home_snapshot(target_id);
  insert into iothome_admin.operations_log(actor_id,action,target,details)
    values(actor,operation,current_home->>'owner',jsonb_build_object('before',previous,'after',current_home));
end $$;
revoke all on function public.iothome_admin_house_profile(jsonb) from public,anon,authenticated;

create or replace function public.iothome_admin_events(
  p_home_id uuid default null, p_kind text default '', p_alerts_only boolean default false,
  p_hours integer default 0, p_search text default '', p_device_id text default null,
  p_before_at timestamptz default null, p_before_id bigint default null
)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog
as $$
declare
  node_ids text[];
  term text := left(lower(btrim(coalesce(p_search, ''))), 100);
begin
  if not public.iothome_is_admin() then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;
  if p_kind is null or p_kind not in ('', 'state', 'safety', 'access',
    'state.light', 'state.fan', 'state.porch_light', 'state.door', 'safety.gas', 'safety.fire')
    or p_hours is null or p_hours not in (0, 1, 24, 168, 720)
    or (p_before_at is null) <> (p_before_id is null) then
    raise exception 'Bộ lọc sự kiện không hợp lệ.' using errcode = '22023';
  end if;
  if p_home_id is not null then
    if not exists (select 1 from iothome_admin.homes h where h.id = p_home_id and not (h.locked and (h.lock_until is null or h.lock_until>now()))) then
      raise exception 'Home is locked or missing' using errcode = '22023';
    end if;
    node_ids := array(select hn.device_id from iothome_admin.home_nodes hn where hn.home_id = p_home_id);
  end if;
  return (
    with candidates as (
      select e.id as sort_id, e.id::text as id, e.device_id, e.kind, e.entity,
        e.state, e.action, e.value, e.occurred_at,
        e.details->>'source' as source,
        case when jsonb_typeof(e.details->'threshold') = 'number' then e.details->'threshold' end as threshold
      from public.home_activity_records e
      where e.occurred_at <= now()
        and (p_hours = 0 or e.occurred_at >= now() - make_interval(hours => p_hours))
        and (node_ids is null or e.device_id = any(node_ids))
        and (p_kind = '' or e.kind = split_part(p_kind, '.', 1))
        and (split_part(p_kind, '.', 2) = '' or e.entity = split_part(p_kind, '.', 2))
        and (not coalesce(p_alerts_only, false) or (e.kind = 'safety' and e.state is true))
        and (p_device_id is null or e.device_id = p_device_id)
        and (term = '' or strpos(lower(e.device_id), term) > 0)
        and (p_before_at is null or (e.occurred_at, e.id) < (p_before_at, p_before_id))
      order by e.occurred_at desc, e.id desc limit 26
    ), page as (
      select * from candidates order by occurred_at desc, sort_id desc limit 25
    )
    select jsonb_build_object(
      'entity_filters', true,
      'rows', coalesce((select jsonb_agg(to_jsonb(page) - 'sort_id'
        order by occurred_at desc, sort_id desc) from page), '[]'::jsonb),
      'next', case when (select count(*) from candidates) = 26 then (
        select jsonb_build_object('id', id, 'at', occurred_at)
        from page order by occurred_at, sort_id limit 1
      ) end
    )
  );
end;
$$;

create or replace function public.iothome_admin_device(
  p_device_id text, p_home_id uuid default null
)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog
as $$
declare
  node record;
begin
  if not public.iothome_is_admin() then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;
  select n.* into node from iothome_admin.known_nodes n
  where n.device_id = p_device_id and (p_home_id is null or (
    n.home_id = p_home_id and exists (
      select 1 from iothome_admin.homes h where h.id = p_home_id and not (h.locked and (h.lock_until is null or h.lock_until>now()))
    )
  ));
  if not found then
    raise exception 'ESP32 không còn khả dụng trong phạm vi đang xem.' using errcode = '22023';
  end if;
  return jsonb_build_object(
    'generated_at', now(), 'home_login', node.home_login,
    'home_name',(select h.profile->>'name' from iothome_admin.homes h where h.id=node.home_id),
    'maintenance_history',(select coalesce(jsonb_agg(to_jsonb(j) order by j.created_at desc),'[]')
      from (select reason,technician,created_at,finished_at,result from iothome_admin.maintenance
        where device_id=p_device_id order by created_at desc limit 5) j),
    'gaps',(select coalesce(jsonb_agg(to_jsonb(g) order by g.resumed desc),'[]') from (
      select * from (select lag(created_at) over(order by created_at) as previous, created_at resumed
        from public.mqtt_messages where device_id=p_device_id and created_at between now()-interval '24 hours' and now()) samples
      where resumed-previous>interval '2 minutes' order by resumed desc limit 5) g),
    'channels', iothome_admin.last_channels(p_device_id),
    'states', iothome_admin.last_states(p_device_id)
  );
end;
$$;

create or replace function public.iothome_admin_acknowledge(
  p_event_id bigint, p_note text, p_home_id uuid default null
)
returns void language plpgsql security definer
set search_path = pg_catalog
as $$
declare
  actor uuid := iothome_admin.require_writer();
  note_text text := btrim(coalesce(p_note, ''));
  event record;
begin
  if note_text !~ '[^[:space:]]' or char_length(note_text) > 240 then
    raise exception 'Nhập ghi chú xác nhận từ 1 đến 240 ký tự.' using errcode = '22023';
  end if;
  if p_home_id is not null then
    perform 1 from iothome_admin.homes h where h.id = p_home_id and not (h.locked and (h.lock_until is null or h.lock_until>now())) for share;
    if not found then
      raise exception 'Nhà đã khóa hoặc đã bị xóa.' using errcode = '22023';
    end if;
  end if;
  select e.device_id, e.entity, e.occurred_at into event
  from public.home_activity_records e
  where e.id = p_event_id and e.kind = 'safety' and e.state is true
    and (p_home_id is null or exists (
      select 1 from iothome_admin.home_nodes n where n.home_id = p_home_id and n.device_id = e.device_id
    ));
  if found then
    perform pg_advisory_xact_lock(hashtextextended(
      'iothome-admin-alert:' || event.device_id || ':' || event.entity, 0
    ));
    perform 1 from iothome_admin.safety_for_device(event.device_id) s
    where s.alert_id = p_event_id::text;
    if not found then
      -- Accept a closed episode's first positive sample only.
      perform 1 where event.occurred_at <= now() and not coalesce((
        select prev.state from public.home_activity_records prev
        where prev.device_id = event.device_id and prev.entity = event.entity and prev.kind = 'safety'
          and prev.state is not null and (prev.occurred_at,prev.id) < (event.occurred_at,p_event_id)
        order by prev.occurred_at desc, prev.id desc limit 1
      ), false);
    end if;
  end if;
  if not found then
    raise exception 'Cảnh báo đã đổi trạng thái hoặc không thuộc nhà này. Hãy làm mới.' using errcode = '22023';
  end if;
  if exists (select 1 from iothome_admin.alert_review_for_episode(
    event.device_id, event.entity, event.occurred_at, p_event_id
  )) then
    raise exception 'Cảnh báo đã được quản trị viên khác xác nhận. Hãy làm mới.' using errcode = '40001';
  end if;
  insert into iothome_admin.alert_reviews(event_id, actor_id, note)
    values (p_event_id, actor, note_text) on conflict do nothing;
  if not found then
    raise exception 'Cảnh báo đã được quản trị viên khác xác nhận. Hãy làm mới.' using errcode = '40001';
  end if;
  insert into iothome_admin.operations_log(actor_id, action, target, details)
  values (actor, 'acknowledge', event.device_id, jsonb_build_object(
    'event_id', p_event_id::text, 'sensor', event.entity,
    'started_at', event.occurred_at, 'note', note_text
  ));
end;
$$;

-- Only the server-side account function may reserve and finish Auth operations.
create table if not exists iothome_admin.account_ops (
  id bigint generated always as identity primary key,
  actor_id uuid not null, target_id uuid, login text not null,
  operation text not null, home_id uuid, make_admin boolean not null,
  status text not null default 'pending', created_at timestamptz not null default now()
);
alter table iothome_admin.account_ops enable row level security;

-- Protect against ownership changes between preflight and Auth deletion.
create or replace function iothome_admin.guard_account_delete()
returns trigger language plpgsql security definer set search_path = pg_catalog as $$
begin
  if exists (select 1 from iothome_admin.homes where owner_id=old.id)
    or exists (select 1 from iothome_admin.members where user_id=old.id) then
    raise exception 'Protected account' using errcode='23503';
  end if;
  return old;
end;
$$;
drop trigger if exists iothome_guard_delete on auth.users;
create trigger iothome_guard_delete before delete on auth.users
for each row execute function iothome_admin.guard_account_delete();

create or replace function public.iothome_account_begin(
  p_actor uuid, p_target uuid, p_login text, p_action text, p_home uuid, p_admin boolean
) returns jsonb language plpgsql security definer set search_path = pg_catalog as $$
declare ticket bigint;
begin
  if not exists (select 1 from iothome_admin.members m join auth.users u on u.id=m.user_id
      where m.user_id=p_actor and coalesce(u.banned_until,'-infinity')<=now()) then
    raise exception 'denied' using errcode='42501';
  end if;
  if p_action='create' then
    if p_target is not null or p_login !~ '^[a-z0-9_]{3,32}$' then raise exception 'invalid'; end if;
    if p_home is not null and (p_admin or not exists (
      select 1 from iothome_admin.homes where id=p_home and (not locked or lock_until<=now())
    )) then raise exception 'home'; end if;
  elsif p_action in ('edit','reset','lock','unlock','delete') then
    lock table iothome_admin.members in share row exclusive mode;
    if exists (select 1 from iothome_admin.account_ops where target_id=p_target
        and status='pending' and created_at > now()-interval '2 minutes') then
      raise exception 'busy';
    end if;
    if p_admin or p_home is not null or p_target=p_actor or not exists (
      select 1 from iothome_admin.home_logins where id=p_target and login=p_login
    ) or exists (select 1 from iothome_admin.members where user_id=p_target)
    then raise exception 'protected'; end if;
    if p_action='delete' and exists (select 1 from iothome_admin.homes where owner_id=p_target)
    then raise exception 'owner'; end if;
  else raise exception 'invalid';
  end if;
  insert into iothome_admin.account_ops(actor_id,target_id,login,operation,home_id,make_admin)
    values(p_actor,p_target,p_login,p_action,p_home,p_admin) returning id into ticket;
  return jsonb_build_object('ticket',ticket::text);
end;
$$;

create or replace function public.iothome_account_finish(p_ticket bigint,p_ok boolean,p_created uuid)
returns text language plpgsql security definer set search_path = pg_catalog as $$
declare op iothome_admin.account_ops; outcome text := 'done';
begin
  select * into strict op from iothome_admin.account_ops where id=p_ticket and status='pending' for update;
  if not p_ok then outcome:='failed';
  elsif op.operation='create' then
    if not exists (select 1 from auth.users where id=p_created and
        email=op.login || '@iothome.invalid' and email_confirmed_at is not null)
      then raise exception 'mismatch'; end if;
    if not exists (select 1 from iothome_admin.members where user_id=op.actor_id for share)
      then outcome:='partial';
    elsif op.make_admin then
      insert into iothome_admin.members(user_id) values(p_created);
      insert into iothome_admin.role_changes(actor_id,target_id,is_admin) values(op.actor_id,p_created,true);
    elsif op.home_id is not null then
      perform 1 from iothome_admin.homes where id=op.home_id and (not locked or lock_until<=now()) for update;
      if found then
        insert into iothome_admin.home_members(home_id,user_id) values(op.home_id,p_created) on conflict do nothing;
      else outcome:='partial'; end if;
    end if;
  end if;
  update iothome_admin.account_ops set status=outcome,target_id=coalesce(target_id,p_created) where id=p_ticket;
  return outcome;
end;
$$;
revoke all on function public.iothome_account_begin(uuid,uuid,text,text,uuid,boolean),
  public.iothome_account_finish(bigint,boolean,uuid) from public,anon,authenticated;
grant execute on function public.iothome_account_begin(uuid,uuid,text,text,uuid,boolean),
  public.iothome_account_finish(bigint,boolean,uuid) to service_role;
create or replace function public.iothome_admin_audit(
  p_search text default '', p_group text default '', p_offset integer default 0
)
returns jsonb language plpgsql stable security definer
set search_path = pg_catalog
as $$
declare
  term text := left(lower(btrim(coalesce(p_search, ''))), 100);
begin
  if not public.iothome_is_admin() then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;
  if p_group is null or p_group not in ('', 'role', 'home', 'safety', 'account','maintenance') then
    raise exception 'Nhóm nhật ký không hợp lệ.' using errcode = '22023';
  end if;
  return (
    with entries as (
      select r.id, r.changed_at, 'role' as category, r.actor_id,
        case when r.is_admin then 'grant' else 'revoke' end as action,
        coalesce(t.login, r.target_id::text) as target, '{}'::jsonb as details
      from iothome_admin.role_changes r
      left join iothome_admin.home_logins t on t.id = r.target_id
      where p_group in ('', 'role')
      union all
      select id, created_at, 'account', actor_id, 'account_' || operation, login,
        jsonb_build_object('status', status, 'home_id', home_id, 'target_id', target_id)
      from iothome_admin.account_ops where p_group in ('', 'account')
      union all
      select o.id, o.occurred_at, case when o.action in ('acknowledge','resolve') then 'safety'
        when o.action in ('plan','start','finish','cancel') then 'maintenance' else 'home' end,
        o.actor_id, o.action, o.target, o.details
      from iothome_admin.operations_log o
      where (p_group = '' and o.action not in ('acknowledge','resolve','plan','start','finish','cancel'))
        or (p_group = 'safety' and o.action in ('acknowledge','resolve'))
        or (p_group = 'maintenance' and o.action in ('plan','start','finish','cancel'))
        or (p_group = 'home' and o.action in ('create','update','lock','unlock','delete'))
    ), matches as (
      select e.*, coalesce(a.login, e.actor_id::text) as actor
      from entries e left join iothome_admin.home_logins a on a.id = e.actor_id
      where term = '' or strpos(lower(concat_ws(' ', a.login, e.actor_id::text, e.target)), term) > 0
    ), page as (
      select * from matches order by changed_at desc, category, id desc
      limit 20 offset greatest(coalesce(p_offset, 0), 0)
    )
    select jsonb_build_object('total', (select count(*) from matches),
      'rows', coalesce((select jsonb_agg(to_jsonb(page) - 'id' - 'actor_id'
        order by changed_at desc, category, id desc) from page), '[]'::jsonb))
  );
end;
$$;

-- These private tables are accessed through the RPCs above.
alter table iothome_admin.members enable row level security;
alter table iothome_admin.role_changes enable row level security;
alter table iothome_admin.operations_log enable row level security;
alter table iothome_admin.alert_reviews enable row level security;
alter table iothome_admin.homes enable row level security;
alter table iothome_admin.home_members enable row level security;
alter table iothome_admin.home_nodes enable row level security;
alter table iothome_admin.initial_installations enable row level security;

revoke all on function public.iothome_admin_homes() from public, anon, authenticated;
revoke all on function public.iothome_my_homes() from public, anon, authenticated;
revoke all on function public.iothome_admin_save_home(uuid, text, text[], text[]) from public, anon, authenticated;
revoke all on function public.iothome_admin_change_home(uuid, text) from public, anon, authenticated;
revoke all on function public.iothome_admin_apply_home(uuid, text, text, text, text[], text[]) from public, anon, authenticated;
revoke all on all functions in schema iothome_admin from public, anon, authenticated;
revoke all on function public.iothome_admin_events(uuid, text, boolean, integer, text, text, timestamptz, bigint) from public, anon, authenticated;
revoke all on function public.iothome_admin_device(text, uuid) from public, anon, authenticated;
revoke all on function public.iothome_admin_acknowledge(bigint, text, uuid) from public, anon, authenticated;
revoke all on function public.iothome_admin_audit(text, text, integer) from public, anon, authenticated;
grant execute on function public.iothome_admin_homes() to authenticated;
grant execute on function public.iothome_my_homes() to authenticated;
grant execute on function public.iothome_admin_save_home(uuid, text, text[], text[]) to authenticated;
grant execute on function public.iothome_admin_change_home(uuid, text) to authenticated;
grant execute on function public.iothome_admin_apply_home(uuid, text, text, text, text[], text[]) to authenticated;
grant execute on function public.iothome_admin_events(uuid, text, boolean, integer, text, text, timestamptz, bigint) to authenticated;
grant execute on function public.iothome_admin_device(text, uuid) to authenticated;
grant execute on function public.iothome_admin_acknowledge(bigint, text, uuid) to authenticated;
grant execute on function public.iothome_admin_audit(text, text, integer) to authenticated;


notify pgrst, 'reload schema';
commit;

-- Verify that the house dashboard entry point is installed and callable by the app role.
select coalesce(
  has_function_privilege(
    'authenticated',
    to_regprocedure('public.iothome_admin_dashboard(uuid)'),
    'EXECUTE'
  ),
  false
) as house_dashboard_ready,
  has_function_privilege('authenticated', 'public.iothome_admin_events(uuid, text, boolean, integer, text, text, timestamptz, bigint)', 'EXECUTE') as events_ready,
  has_function_privilege('authenticated', 'public.iothome_admin_device(text, uuid)', 'EXECUTE') as diagnostics_ready,
  has_function_privilege('authenticated', 'public.iothome_admin_acknowledge(bigint, text, uuid)', 'EXECUTE') as alerts_ready,
  has_function_privilege('authenticated', 'public.iothome_admin_audit(text, text, integer)', 'EXECUTE') as audit_ready,
  has_function_privilege('authenticated', 'public.iothome_my_homes()', 'EXECUTE') as my_homes_ready,
  has_function_privilege('authenticated', 'public.iothome_admin_apply_home(uuid, text, text, text, text[], text[])', 'EXECUTE') as home_revision_ready;
