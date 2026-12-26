-- Vlasnik može zatražiti blokadu termina na svojim apartmanima, a upravitelj je odobrava ili odbija.
-- Zalijepite cijelo u Supabase SQL Editor i kliknite Run. Sigurno je pokrenuti više puta.

create table if not exists blockreq(id text primary key, data jsonb not null, updated_at timestamptz default now());
alter table blockreq enable row level security;

drop policy if exists br_admin on blockreq;
drop policy if exists br_owner on blockreq;
create policy br_admin on blockreq for all using (is_admin()) with check (is_admin());
create policy br_owner on blockreq for select using (data->>'unit' in (select my_unit_ids()));
grant select, insert, update, delete on blockreq to authenticated;

-- Vlasnik šalje zahtjev (od = prva noć, do = dan kad je apartman opet slobodan). Kalendar se time ne mijenja.
create or replace function owner_block_request(p_unit text, p_from date, p_to date, p_note text) returns text
language plpgsql security definer set search_path=public as $$
declare nid text; f text := to_char(p_from,'YYYY-MM-DD'); t text := to_char(p_to,'YYYY-MM-DD');
begin
  if p_unit is null or not exists(select 1 from my_unit_ids() m where m = p_unit) then raise exception 'Nemate pristup ovom apartmanu.'; end if;
  if p_from is null or p_to is null or p_to <= p_from then raise exception 'Datum odlaska mora biti nakon dolaska.'; end if;
  if p_from < current_date - 1 then raise exception 'Termin je već prošao.'; end if;
  if p_to - p_from > 366 then raise exception 'Termin je predug (najviše godinu dana).'; end if;
  if length(coalesce(p_note,'')) > 500 then raise exception 'Napomena je preduga.'; end if;
  perform pg_advisory_xact_lock(hashtext('blok:' || p_unit));
  if exists(select 1 from bookings where data->>'unit' = p_unit and coalesce(data->>'canc','') <> 'true' and data->>'from' < t and data->>'to' > f)
    then raise exception 'Termin je već zauzet.'; end if;
  if exists(select 1 from blockreq where data->>'unit' = p_unit and data->>'status' = 'new' and data->>'from' < t and data->>'to' > f)
    then raise exception 'Za taj termin već postoji zahtjev koji čeka odgovor.'; end if;
  if (select count(*) from blockreq where data->>'unit' = p_unit and data->>'status' = 'new') >= 20 then raise exception 'Previše zahtjeva čeka odgovor.'; end if;
  nid := gen_random_uuid()::text;
  insert into blockreq(id, data) values (nid, jsonb_build_object('unit', p_unit, 'from', f, 'to', t, 'note', trim(coalesce(p_note,'')),
    'by', (select email from auth.users where id = auth.uid()), 'status', 'new', 'created', now()));
  return nid;
end $$;

-- Vlasnik povlači zahtjev dok još nije riješen.
create or replace function owner_block_cancel(p_id text) returns void
language plpgsql security definer set search_path=public as $$
begin
  delete from blockreq where id = p_id and data->>'status' = 'new' and data->>'unit' in (select my_unit_ids());
  if not found then raise exception 'Zahtjev je već riješen ili ne postoji.'; end if;
end $$;

-- Upravitelj odobrava (nastaje blokada u kalendaru) ili odbija. Sve se sprema odjednom.
create or replace function admin_block_decide(p_id text, p_ok boolean, p_reply text) returns void
language plpgsql security definer set search_path=public as $$
declare d jsonb;
begin
  if not is_admin() then raise exception 'Samo upravitelj.'; end if;
  select data into d from blockreq where id = p_id for update;
  if d is null then raise exception 'Zahtjev više ne postoji (vlasnik ga je povukao).'; end if;
  if d->>'status' <> 'new' then raise exception 'Zahtjev je već riješen.'; end if;
  if p_ok then
    if exists(select 1 from bookings where data->>'unit' = d->>'unit' and coalesce(data->>'canc','') <> 'true' and data->>'from' < d->>'to' and data->>'to' > d->>'from')
      then raise exception 'Termin je u međuvremenu zauzet.'; end if;
    insert into bookings(id, data) values ('blk-' || p_id, jsonb_build_object('unit', d->>'unit', 'from', d->>'from', 'to', d->>'to',
      'guest', 'Vlasnik', 'ch', 'block', 'amount', 0, 'note', coalesce(d->>'note',''), 'tin', '14:00', 'tout', '10:00', 'canc', false));
  end if;
  update blockreq set data = d || jsonb_build_object('status', case when p_ok then 'ok' else 'no' end, 'reply', left(trim(coalesce(p_reply,'')), 500), 'decided', now()), updated_at = now() where id = p_id;
end $$;

revoke execute on function owner_block_request(text, date, date, text), owner_block_cancel(text), admin_block_decide(text, boolean, text) from public;
grant execute on function owner_block_request(text, date, date, text), owner_block_cancel(text), admin_block_decide(text, boolean, text) to authenticated;

do $$ begin
  alter publication supabase_realtime add table blockreq;
exception when duplicate_object then null; end $$;
