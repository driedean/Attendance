-- Paste all of this into Supabase > SQL Editor and click Run. Keeps existing data; safe to run again.
create table if not exists profiles (
  id uuid primary key references auth.users on delete cascade,
  full_name text,
  role text not null default 'player' check (role in ('admin','captain','player'))
);
create table if not exists players (
  id bigint generated always as identity primary key,
  full_name text not null,
  department text not null,
  date_joined date not null,
  sports text[] not null check (cardinality(sports) > 0 and sports <@ array['Table tennis','Lawn tennis','Athletics']),
  active boolean not null default true
);
create table if not exists activities (
  id bigint generated always as identity primary key,
  sport text not null check (sport in ('Table tennis','Lawn tennis','Athletics')),
  type text not null,
  activity_date date not null,
  venue text not null,
  coach text not null,
  duration_minutes int not null check (duration_minutes > 0)
);
create table if not exists attendance (
  id bigint generated always as identity primary key,
  activity_id bigint not null references activities on delete cascade,
  player_id bigint not null references players on delete cascade,
  status text not null default 'pending' check (status in ('pending','available','late','absent')),
  comment text,
  updated_at timestamptz,
  updated_by text,
  unique (activity_id, player_id)
);

create or replace function my_role() returns text language sql stable security definer set search_path = public
as $$ select role from profiles where id = auth.uid() $$;

create or replace function new_user() returns trigger language plpgsql security definer set search_path = public as $$
begin insert into profiles (id, full_name) values (new.id, new.email); return new; end $$;
drop trigger if exists on_user on auth.users;
create trigger on_user after insert on auth.users for each row execute function new_user();

-- New activity: create a register entry for every active player of that sport
create or replace function fill_register() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into attendance (activity_id, player_id)
  select new.id, id from players where active and new.sport = any(sports);
  return new;
end $$;
drop trigger if exists on_activity on activities;
create trigger on_activity after insert on activities for each row execute function fill_register();

-- The server stamps who changed attendance and when
create or replace function stamp() returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.activity_id := old.activity_id; new.player_id := old.player_id;
  new.updated_at := now();
  new.updated_by := (select full_name from profiles where id = auth.uid());
  return new;
end $$;
drop trigger if exists on_mark on attendance;
create trigger on_mark before update on attendance for each row execute function stamp();

alter table profiles enable row level security;
alter table players enable row level security;
alter table activities enable row level security;
alter table attendance enable row level security;

drop policy if exists read on profiles;
create policy read on profiles for select to authenticated using (true);
drop policy if exists read on players;
create policy read on players for select to authenticated using (true);
drop policy if exists read on activities;
create policy read on activities for select to authenticated using (true);
drop policy if exists read on attendance;
create policy read on attendance for select to authenticated using (true);
drop policy if exists admin on players;
create policy admin on players for all to authenticated using (my_role()='admin') with check (my_role()='admin');
drop policy if exists admin on activities;
create policy admin on activities for all to authenticated using (my_role()='admin') with check (my_role()='admin');
drop policy if exists mark on attendance;
create policy mark on attendance for update to authenticated using (my_role() in ('admin','captain')) with check (my_role() in ('admin','captain'));

grant select on profiles to authenticated;
grant select, insert, update, delete on players, activities to authenticated;
grant select, update on attendance to authenticated;

-- A new or changed player gets entries for activities dated on or after their joining date
create or replace function fill_player() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.active then
    insert into attendance (activity_id, player_id)
    select a.id, new.id from activities a
    where a.sport = any(new.sports) and a.activity_date >= new.date_joined
    on conflict (activity_id, player_id) do nothing;
  end if;
  return new;
end $$;
drop trigger if exists on_player on players;
drop trigger if exists on_player on players;
create trigger on_player after insert or update of active, sports, date_joined on players
for each row execute function fill_player();

-- A new activity gets entries for all active players of that sport
create or replace function fill_register() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into attendance (activity_id, player_id)
  select new.id, id from players where active and new.sport = any(sports)
  on conflict (activity_id, player_id) do nothing;
  return new;
end $$;
drop trigger if exists on_activity on activities;
drop trigger if exists on_activity on activities;
create trigger on_activity after insert on activities for each row execute function fill_register();

-- Fill in entries missing for records you already added
insert into attendance (activity_id, player_id)
select a.id, p.id from activities a join players p on a.sport = any(p.sports)
where p.active and a.activity_date >= p.date_joined
on conflict (activity_id, player_id) do nothing;

grant select, update on profiles to service_role;

insert into profiles (id, full_name) select id, email from auth.users on conflict (id) do nothing;
