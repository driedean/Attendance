-- Run once in Supabase > SQL Editor
create table profiles (
  id uuid primary key references auth.users on delete cascade,
  full_name text,
  role text not null default 'player' check (role in ('admin','captain','player'))
);
create table players (
  id bigint generated always as identity primary key,
  full_name text not null,
  department text not null,
  date_joined date not null,
  sports text[] not null check (cardinality(sports) > 0 and sports <@ array['Table tennis','Lawn tennis','Athletics']),
  active boolean not null default true
);
create table activities (
  id bigint generated always as identity primary key,
  sport text not null check (sport in ('Table tennis','Lawn tennis','Athletics')),
  type text not null,
  activity_date date not null,
  venue text not null,
  coach text not null,
  duration_minutes int not null check (duration_minutes > 0)
);
create table attendance (
  id bigint generated always as identity primary key,
  activity_id bigint not null references activities on delete cascade,
  player_id bigint not null references players on delete cascade,
  status text not null default 'pending' check (status in ('pending','available','late','absent')),
  comment text,
  updated_at timestamptz,
  updated_by text,
  unique (activity_id, player_id)
);

create function my_role() returns text language sql stable security definer set search_path = public
as $$ select role from profiles where id = auth.uid() $$;

create function new_user() returns trigger language plpgsql security definer set search_path = public as $$
begin insert into profiles (id, full_name) values (new.id, new.email); return new; end $$;
create trigger on_user after insert on auth.users for each row execute function new_user();

-- New activity: create a register entry for every active player of that sport
create function fill_register() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into attendance (activity_id, player_id)
  select new.id, id from players where active and new.sport = any(sports);
  return new;
end $$;
create trigger on_activity after insert on activities for each row execute function fill_register();

-- The server stamps who changed attendance and when
create function stamp() returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.activity_id := old.activity_id; new.player_id := old.player_id;
  new.updated_at := now();
  new.updated_by := (select full_name from profiles where id = auth.uid());
  return new;
end $$;
create trigger on_mark before update on attendance for each row execute function stamp();

alter table profiles enable row level security;
alter table players enable row level security;
alter table activities enable row level security;
alter table attendance enable row level security;

create policy read on profiles for select to authenticated using (true);
create policy read on players for select to authenticated using (true);
create policy read on activities for select to authenticated using (true);
create policy read on attendance for select to authenticated using (true);
create policy admin on players for all to authenticated using (my_role()='admin') with check (my_role()='admin');
create policy admin on activities for all to authenticated using (my_role()='admin') with check (my_role()='admin');
create policy mark on attendance for update to authenticated using (my_role() in ('admin','captain')) with check (my_role() in ('admin','captain'));

grant select on profiles to authenticated;
grant select, insert, update, delete on players, activities to authenticated;
grant select, update on attendance to authenticated;
