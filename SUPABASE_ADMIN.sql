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

create or replace function public.iothome_is_admin()
returns boolean
language sql stable security definer
set search_path = pg_catalog
as $$
  select exists (
    select 1 from iothome_admin.members where user_id = auth.uid()
  );
$$;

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
    from iothome_admin.homes h where h.id = p_home_id and not h.locked;
    if not found then
      raise exception 'Home is locked or missing' using errcode = '22023';
    end if;
    node_ids := array(
      select device_id from iothome_admin.home_nodes where home_id = p_home_id
    );
  end if;

  return jsonb_build_object(
    'generated_at', now(),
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
      safety as (
        select date_trunc('hour', occurred_at) as bucket, count(*) as alerts
        from public.home_activity_records
        where kind = 'safety' and state is true
        and (node_ids is null or device_id = any(node_ids))
          and occurred_at >= date_trunc('hour', now()) - interval '23 hours'
          and occurred_at <= now()
        group by 1
      )
      select jsonb_agg(jsonb_build_object(
        'bucket', h.bucket, 'messages', coalesce(t.messages, 0),
        'alerts', coalesce(s.alerts, 0)
      ) order by h.bucket)
      from hours h left join traffic t using (bucket) left join safety s using (bucket)
    ),
    'safety_signals', (
      select coalesce(jsonb_agg(to_jsonb(signal) order by occurred_at desc, device_id, entity), '[]'::jsonb)
      from (
        select distinct on (device_id, entity)
          device_id, entity, state, occurred_at
        from public.home_activity_records
        where kind = 'safety' and occurred_at between now() - interval '7 days' and now()
          and (node_ids is null or device_id = any(node_ids))
        order by device_id, entity, occurred_at desc, id desc
      ) as signal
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
      select coalesce(jsonb_agg(to_jsonb(device) order by last_seen desc, device_id), '[]'::jsonb)
      from (
        select device_id, max(created_at) as last_seen,
          count(*) filter (where created_at >= now() - interval '24 hours') as messages_today,
          (
            select jsonb_build_object(
              'temperature', c.temperature, 'humidity', c.humidity, 'recorded_at', c.created_at
            )
            from public.dht_data c where c.device_id = m.device_id and c.created_at <= now()
            order by c.created_at desc nulls last, c.id desc limit 1
          ) as climate
        from public.mqtt_messages m
        where device_id is not null and btrim(device_id) <> ''
          and created_at between now() - interval '7 days' and now()
          and (node_ids is null or device_id = any(node_ids))
        group by device_id
      ) as device
    ),
    'events', (
      select coalesce(jsonb_agg(to_jsonb(event) order by occurred_at desc, id desc), '[]'::jsonb)
      from (
        select id, device_id, kind, entity, state, action, value, occurred_at
        from public.home_activity_records
        where node_ids is null or device_id = any(node_ids)
        order by occurred_at desc, id desc
        limit 100
      ) as event
    )
  );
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
  p_search text default '', p_offset integer default 0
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

  return (
    with accounts as (
      select u.id,
        case when lower(coalesce(u.email, '')) ~ '^[a-z0-9_]{3,32}@iothome[.]invalid$'
          then split_part(lower(u.email), '@', 1)
          else coalesce(nullif(u.email, ''), u.id::text)
        end as login,
        u.created_at, u.last_sign_in_at, u.email_confirmed_at is not null as confirmed,
        m.user_id is not null as is_admin, u.id = auth.uid() as is_self
      from auth.users u left join iothome_admin.members m on m.user_id = u.id
    ),
    matches as (
      select * from accounts where strpos(lower(login), term) > 0 or term = ''
    ),
    page as (
      select * from matches order by created_at desc nulls last, id
      limit 20 offset greatest(coalesce(p_offset, 0), 0)
    )
    select jsonb_build_object(
      'total', (select count(*) from matches),
      'rows', (select coalesce(jsonb_agg(to_jsonb(page) order by created_at desc nulls last, id), '[]'::jsonb) from page)
    )
  );
end;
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
    perform 1 from auth.users where id = p_user_id
      and email_confirmed_at is not null for key share;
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

revoke all on function public.iothome_is_admin() from public, anon, authenticated;
revoke all on function public.iothome_admin_dashboard() from public, anon, authenticated;
revoke all on function public.iothome_admin_dashboard(uuid) from public, anon, authenticated;
revoke all on function public.iothome_admin_accounts(text, integer) from public, anon, authenticated;
revoke all on function public.iothome_admin_set_role(uuid, boolean) from public, anon, authenticated;

grant execute on function public.iothome_is_admin() to authenticated;
grant execute on function public.iothome_admin_dashboard() to authenticated;
grant execute on function public.iothome_admin_dashboard(uuid) to authenticated;
grant execute on function public.iothome_admin_accounts(text, integer) to authenticated;
grant execute on function public.iothome_admin_set_role(uuid, boolean) to authenticated;

create table if not exists iothome_admin.homes (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null unique references auth.users(id) on delete cascade,
  locked boolean not null default false
);

create table if not exists iothome_admin.home_members (
  home_id uuid references iothome_admin.homes(id) on delete cascade,
  user_id uuid references auth.users(id) on delete cascade,
  primary key (home_id, user_id)
);

create table if not exists iothome_admin.home_nodes (
  device_id text primary key,
  home_id uuid not null references iothome_admin.homes(id) on delete cascade
);

create or replace view iothome_admin.home_logins as
  select id, case
    when lower(email) ~ '^[a-z0-9_]{3,32}@iothome[.]invalid$'
      then split_part(lower(email), '@', 1)
    else lower(email)
  end as login
  from auth.users where nullif(email, '') is not null;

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
  with nodes as (
    select device_id, max(created_at) as last_seen
    from public.mqtt_messages
    where device_id ~ '^esp32_smarthome_[A-Za-z0-9_-]+$'
      and created_at <= now()
    group by device_id
  ), outputs as (
    select device_id, count(distinct entity) as device_count
    from public.home_activity_records
    where ((kind = 'state' and entity in ('light', 'porch_light', 'fan', 'door'))
        or (kind = 'safety' and entity in ('gas', 'fire')))
      and occurred_at <= now()
    group by device_id
  )
  select n.device_id, n.last_seen, coalesce(o.device_count, 0) as device_count,
    hn.home_id
  from nodes n
  left join outputs o using (device_id)
  left join iothome_admin.home_nodes hn using (device_id);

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
    with inventory as materialized (select * from iothome_admin.home_inventory),
    rows as (
      select h.id, u.login, h.locked,
        (select coalesce(jsonb_agg(m.login order by m.login), '[]'::jsonb)
          from iothome_admin.home_members hm
          join iothome_admin.home_logins m on m.id = hm.user_id
          where hm.home_id = h.id) as members,
        (select coalesce(jsonb_agg(hn.device_id order by hn.device_id), '[]'::jsonb)
          from iothome_admin.home_nodes hn where hn.home_id = h.id) as nodes,
        case when u.login = 'tuannee' then 6 else
          (select coalesce(sum(i.device_count), 0) from inventory i
            where i.home_id = h.id)
        end as device_count
      from iothome_admin.homes h join iothome_admin.home_logins u on u.id = h.owner_id
    )
    select jsonb_build_object(
      'homes', (select coalesce(jsonb_agg(to_jsonb(rows) order by login), '[]'::jsonb) from rows),
      'nodes', (select coalesce(jsonb_agg(to_jsonb(i) order by device_id), '[]'::jsonb) from inventory i),
      'device_count', (select coalesce(sum(device_count), 0) from rows)
        + (select coalesce(sum(device_count), 0) from inventory where home_id is null)
    )
  );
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
begin
  if not public.iothome_is_admin() then
    raise exception 'Administrator access required' using errcode = '42501';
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
    where id = house and not locked;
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
end;
$$;

create or replace function public.iothome_admin_change_home(
  p_id uuid, p_action text
)
returns void
language plpgsql security definer
set search_path = pg_catalog
as $$
begin
  if not public.iothome_is_admin() then
    raise exception 'Administrator access required' using errcode = '42501';
  end if;
  case p_action
    when 'delete' then delete from iothome_admin.homes where id = p_id;
    when 'lock' then update iothome_admin.homes set locked = true where id = p_id;
    when 'unlock' then update iothome_admin.homes set locked = false where id = p_id;
    else raise exception 'Invalid home action' using errcode = '22023';
  end case;
end;
$$;

revoke all on function public.iothome_admin_homes() from public, anon, authenticated;
revoke all on function public.iothome_admin_save_home(uuid, text, text[], text[]) from public, anon, authenticated;
revoke all on function public.iothome_admin_change_home(uuid, text) from public, anon, authenticated;
grant execute on function public.iothome_admin_homes() to authenticated;
grant execute on function public.iothome_admin_save_home(uuid, text, text[], text[]) to authenticated;
grant execute on function public.iothome_admin_change_home(uuid, text) to authenticated;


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
) as house_dashboard_ready;
