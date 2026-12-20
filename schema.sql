-- Apartmani: shema baze za Supabase. Zalijepite cijelo u SQL Editor i kliknite Run.

create table if not exists app_users(
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null default 'owner' check (role in ('admin','owner')),
  owner_name text
);

create table if not exists units   (id text primary key, data jsonb not null, updated_at timestamptz default now());
create table if not exists bookings(id text primary key, data jsonb not null, updated_at timestamptz default now());
create table if not exists exp     (id text primary key, data jsonb not null, updated_at timestamptz default now());
create table if not exists tpl     (id text primary key, data jsonb not null, updated_at timestamptz default now());

-- pomoćne funkcije
create or replace function is_admin() returns boolean language sql stable security definer set search_path=public as
$$ select exists(select 1 from app_users where user_id=auth.uid() and role='admin') $$;

create or replace function my_owner() returns text language sql stable security definer set search_path=public as
$$ select owner_name from app_users where user_id=auth.uid() and role='owner' $$;

create or replace function my_unit_ids() returns setof text language sql stable security definer set search_path=public as
$$ select id from units where my_owner() is not null and data->>'owner' = my_owner() $$;

-- sigurnost po recima
alter table app_users enable row level security;
alter table units    enable row level security;
alter table bookings enable row level security;
alter table exp      enable row level security;
alter table tpl      enable row level security;

create policy au_self  on app_users for select using (user_id=auth.uid() or is_admin());

create policy u_admin  on units    for all using (is_admin()) with check (is_admin());
create policy b_admin  on bookings for all using (is_admin()) with check (is_admin());
create policy e_admin  on exp      for all using (is_admin()) with check (is_admin());
create policy t_admin  on tpl      for all using (is_admin()) with check (is_admin());

create policy u_owner  on units    for select using (id in (select my_unit_ids()));
create policy b_owner  on bookings for select using (data->>'unit' in (select my_unit_ids()));
create policy e_owner  on exp      for select using (data->>'unit' in (select my_unit_ids()));
create policy t_owner  on tpl      for select using (my_owner() is not null and id in ('cfg','seasons'));

-- upravitelj dodjeljuje vlasniku pristup (po e-mailu) iz aplikacije
create or replace function admin_set_owner(p_email text, p_owner text) returns void
language plpgsql security definer set search_path=public as $$
declare uid uuid;
begin
  if not is_admin() then raise exception 'samo upravitelj'; end if;
  select id into uid from auth.users where lower(email)=lower(p_email);
  if uid is null then raise exception 'korisnik % nije registriran', p_email; end if;
  if p_owner is null or p_owner='' then delete from app_users where user_id=uid and role='owner';
  else insert into app_users(user_id,role,owner_name) values(uid,'owner',p_owner)
       on conflict (user_id) do update set owner_name=excluded.owner_name where app_users.role='owner'; end if;
end $$;

create or replace function admin_list_access() returns table(email text, owner_name text) language sql stable security definer set search_path=public as
$$ select u.email::text, a.owner_name from app_users a join auth.users u on u.id=a.user_id where a.role='owner' and is_admin() $$;

-- trenutni prikaz promjena uživo
alter publication supabase_realtime add table units, bookings, exp, tpl;

-- ZADNJI KORAK, nakon što se u aplikaciji registrirate: zamijenite e-mail svojim i pokrenite
-- insert into app_users(user_id,role) select id,'admin' from auth.users where email='VAS@EMAIL.COM';
