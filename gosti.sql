-- Stranica za goste i online prijava gostiju (za eVisitor).
-- Zalijepite cijelo u Supabase SQL Editor i kliknite Run. Sigurno je pokrenuti više puta.

create table if not exists checkins(id text primary key, data jsonb not null, updated_at timestamptz default now());
alter table checkins enable row level security;

drop policy if exists c_admin on checkins;
drop policy if exists c_owner on checkins;
create policy c_admin on checkins for all using (is_admin()) with check (is_admin());
create policy c_owner on checkins for select using (data->>'unit' in (select my_unit_ids()));

grant select, insert, update, delete on checkins to authenticated;

-- Javni podaci apartmana za stranicu gosta (samo ono što je upisano za goste, ništa drugo).
create or replace function guest_info(p_key text) returns jsonb
language sql stable security definer set search_path=public as $$
  select jsonb_build_object('name', data->>'name', 'obj', data->>'obj', 'info', data->>'info', 'g', coalesce(data->'g','{}'::jsonb))
  from units where length(coalesce(p_key,'')) >= 12 and data->>'gk' = p_key limit 1
$$;

-- Gost šalje prijavu. Vidi je samo upravitelj (i vlasnik tog apartmana).
create or replace function guest_checkin(p_key text, p_data jsonb) returns text
language plpgsql security definer set search_path=public as $$
declare u text; nid text; n int;
begin
  if length(coalesce(p_key,'')) < 12 then raise exception 'invalid link'; end if;
  select id into u from units where data->>'gk' = p_key limit 1;
  if u is null then raise exception 'invalid link'; end if;
  if jsonb_typeof(p_data) <> 'object' or length(p_data::text) > 40000 then raise exception 'invalid data'; end if;
  if jsonb_typeof(p_data->'guests') <> 'array' or jsonb_array_length(p_data->'guests') not between 1 and 20 then raise exception 'invalid guests'; end if;
  select count(*) into n from checkins where data->>'unit' = u and (data->>'created')::timestamptz > now() - interval '1 hour';
  if n >= 20 then raise exception 'too many requests, try later'; end if;
  nid := gen_random_uuid()::text;
  insert into checkins(id, data) values (nid, p_data || jsonb_build_object('unit', u, 'created', now(), 'status', 'new'));
  return nid;
end $$;

revoke execute on function guest_info(text) from public;
revoke execute on function guest_checkin(text, jsonb) from public;
grant execute on function guest_info(text) to anon, authenticated;
grant execute on function guest_checkin(text, jsonb) to anon, authenticated;

do $$ begin
  alter publication supabase_realtime add table checkins;
exception when duplicate_object then null; end $$;
