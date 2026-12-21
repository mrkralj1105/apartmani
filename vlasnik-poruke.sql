-- Vlasnik smije slati WhatsApp poruke gostima svojih apartmana i imati vlastite tekstove poruka.
-- Zalijepite cijelo u Supabase SQL Editor i kliknite Run. Sigurno je pokrenuti više puta.

-- vlasnik čita postavke, upraviteljeve tekstove WhatsApp poruka (w_...) i svoje tekstove (own:<ime vlasnika>:...)
drop policy if exists t_owner on tpl;
create policy t_owner on tpl for select using (
  my_owner() is not null and (id in ('cfg','seasons') or starts_with(id, 'w_') or starts_with(id, 'own:' || my_owner() || ':')));

-- vlasnik sprema samo svoje tekstove poruka
drop policy if exists t_owner_ins on tpl;
drop policy if exists t_owner_upd on tpl;
create policy t_owner_ins on tpl for insert with check (my_owner() is not null and starts_with(id, 'own:' || my_owner() || ':w_'));
create policy t_owner_upd on tpl for update using (my_owner() is not null and starts_with(id, 'own:' || my_owner() || ':w_'))
  with check (my_owner() is not null and starts_with(id, 'own:' || my_owner() || ':w_'));

-- vlasnik označava poruku kao poslanu (ws) i mijenja jezik poruke (wl) samo na rezervacijama svojih apartmana
create or replace function owner_set_msg(p_id text, p_ws jsonb, p_wl text) returns void
language plpgsql security definer set search_path=public as $$
begin
  if my_owner() is null then raise exception 'samo vlasnik'; end if;
  if p_wl is not null and p_wl not in ('hr','en','de') then raise exception 'neispravan jezik'; end if;
  if p_ws is not null and jsonb_typeof(p_ws) <> 'object' then raise exception 'neispravni podaci'; end if;
  update bookings set
    data = case when p_ws is null then data else jsonb_set(data, '{ws}', p_ws) end
           || case when p_wl is null then '{}'::jsonb else jsonb_build_object('wl', p_wl) end,
    updated_at = now()
  where id = p_id and data->>'unit' in (select my_unit_ids());
  if not found then raise exception 'rezervacija nije pronađena'; end if;
end $$;

revoke execute on function owner_set_msg(text, jsonb, text) from public;
grant execute on function owner_set_msg(text, jsonb, text) to authenticated;
