create table profiles (
  id uuid primary key references auth.users on delete cascade,
  num_id bigint generated always as identity unique,
  name text not null default 'User',
  coins int not null default 100,
  diamonds int not null default 0,
  agency_id uuid,
  host_status text not null default 'none',
  last_claim timestamptz
);
create table agencies (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null unique references profiles(id) on delete cascade,
  name text not null,
  code text not null unique
);
create table rooms (
  id uuid primary key default gen_random_uuid(),
  owner uuid not null references profiles(id) on delete cascade,
  owner_name text not null,
  title text not null,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create table seats (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references rooms(id) on delete cascade,
  idx int not null check (idx between 0 and 7),
  user_id uuid not null references profiles(id) on delete cascade,
  name text not null,
  num_id bigint not null,
  unique (room_id, idx),
  unique (room_id, user_id)
);
create table messages (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references rooms(id) on delete cascade,
  user_id uuid not null references profiles(id) on delete cascade,
  name text not null,
  body text not null check (length(body) <= 300),
  kind text not null default 'chat',
  created_at timestamptz not null default now()
);

alter table profiles enable row level security;
alter table agencies enable row level security;
alter table rooms enable row level security;
alter table seats enable row level security;
alter table messages enable row level security;

create policy p_sel on profiles for select to authenticated using (true);
create policy p_upd on profiles for update to authenticated using (id = auth.uid());
revoke update on profiles from authenticated, anon;
grant update (name) on profiles to authenticated;

create policy a_sel on agencies for select to authenticated using (true);
create policy r_sel on rooms for select to authenticated using (true);
create policy r_ins on rooms for insert to authenticated with check (owner = auth.uid());
create policy r_upd on rooms for update to authenticated using (owner = auth.uid());
create policy s_sel on seats for select to authenticated using (true);
create policy s_ins on seats for insert to authenticated with check (user_id = auth.uid());
create policy s_del on seats for delete to authenticated using (
  user_id = auth.uid() or exists (select 1 from rooms r where r.id = room_id and r.owner = auth.uid()));
create policy m_sel on messages for select to authenticated using (true);
create policy m_ins on messages for insert to authenticated with check (user_id = auth.uid() and kind = 'chat');

alter table seats replica identity full;
alter publication supabase_realtime add table rooms, seats, messages;

create function handle_new_user() returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into profiles(id, name) values (new.id, coalesce(nullif(new.raw_user_meta_data->>'name',''), 'User'));
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users for each row execute function handle_new_user();

create function create_agency(p_name text) returns void language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from agencies where owner = auth.uid()) then raise exception 'لديك وكالة بالفعل'; end if;
  if (select agency_id from profiles where id = auth.uid()) is not null then raise exception 'أنت منضم لوكالة، غادرها أولًا'; end if;
  insert into agencies(owner, name, code) values (auth.uid(), p_name, upper(substr(md5(random()::text || clock_timestamp()::text), 1, 6)));
end $$;

create function join_agency(p_code text) returns void language plpgsql security definer set search_path = public as $$
declare a agencies;
begin
  select * into a from agencies where code = upper(trim(p_code));
  if a.id is null then raise exception 'كود الوكالة غير صحيح'; end if;
  if a.owner = auth.uid() then raise exception 'لا يمكنك الانضمام لوكالتك'; end if;
  if (select agency_id from profiles where id = auth.uid()) is not null then raise exception 'أنت منضم لوكالة بالفعل'; end if;
  update profiles set agency_id = a.id, host_status = 'pending' where id = auth.uid();
end $$;

create function approve_host(p_host uuid, p_ok boolean) returns void language plpgsql security definer set search_path = public as $$
declare a agencies;
begin
  select * into a from agencies where owner = auth.uid();
  if a.id is null then raise exception 'لا تملك وكالة'; end if;
  update profiles set
    host_status = case when p_ok then 'approved' else 'none' end,
    agency_id = case when p_ok then agency_id else null end
  where id = p_host and agency_id = a.id;
end $$;

create function leave_agency() returns void language plpgsql security definer set search_path = public as $$
begin
  update profiles set agency_id = null, host_status = 'none' where id = auth.uid();
end $$;

create function claim_daily() returns boolean language plpgsql security definer set search_path = public as $$
begin
  update profiles set coins = coins + 100, last_claim = now()
  where id = auth.uid() and (last_claim is null or last_claim < now() - interval '24 hours');
  return found;
end $$;

create function send_gift(p_room uuid, p_receiver uuid, p_gift text, p_cost int) returns void language plpgsql security definer set search_path = public as $$
declare s profiles; r profiles;
begin
  if p_cost <= 0 or p_receiver = auth.uid() then raise exception 'عملية غير صالحة'; end if;
  select * into s from profiles where id = auth.uid() for update;
  if s.coins < p_cost then raise exception 'رصيدك غير كافٍ'; end if;
  select * into r from profiles where id = p_receiver;
  if r.id is null then raise exception 'المستلم غير موجود'; end if;
  update profiles set coins = coins - p_cost where id = s.id;
  update profiles set diamonds = diamonds + p_cost where id = r.id;
  insert into messages(room_id, user_id, name, body, kind) values (p_room, s.id, s.name, 'أرسل ' || p_gift || ' إلى ' || r.name, 'gift');
end $$;
