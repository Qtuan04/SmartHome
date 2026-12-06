begin;

create table if not exists public.users (
  id uuid primary key references auth.users (id) on delete cascade,
  username text not null unique check (username ~ '^[a-z0-9_]{3,32}$'),
  created_at timestamptz not null default now()
);

alter table public.users enable row level security;
revoke all on public.users from public, anon, authenticated;
grant select on public.users to authenticated;

drop policy if exists users_read_own_profile on public.users;
create policy users_read_own_profile
  on public.users for select to authenticated
  using ((select auth.uid()) = id);

create or replace function public.iothome_store_user_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.users (id, username, created_at)
  values (new.id, split_part(new.email, '@', 1), new.created_at)
  on conflict do nothing;
  return new;
end;
$$;

revoke all on function public.iothome_store_user_profile()
  from public, anon, authenticated;

drop trigger if exists iothome_store_user_profile on auth.users;
create trigger iothome_store_user_profile
  after insert on auth.users
  for each row
  when (new.email ~ '^[a-z0-9_]{3,32}@iothome[.]invalid$')
  execute function public.iothome_store_user_profile();

insert into public.users (id, username, created_at)
select id, split_part(email, '@', 1), created_at
from auth.users
where email ~ '^[a-z0-9_]{3,32}@iothome[.]invalid$'
on conflict do nothing;

commit;
