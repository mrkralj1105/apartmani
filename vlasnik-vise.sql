-- Jedan e-mail (račun) može imati pristup apartmanima više vlasnika (npr. Jasna i Luka vide apartmane oboje).
-- Računi i knjiga prometa ostaju odvojeni po vlasniku. Zalijepite cijelo u Supabase SQL Editor i kliknite Run.

create table if not exists owner_links(
  user_id uuid not null references auth.users(id) on delete cascade,
  owner_name text not null,
  primary key (user_id, owner_name));
alter table owner_links enable row level security;
drop policy if exists ol_sel on owner_links;
create policy ol_sel on owner_links for select using (user_id = auth.uid() or is_admin());
grant select on owner_links to authenticated;

-- sva imena vlasnika kojima prijavljeni korisnik ima pristup
create or replace function my_owners() returns setof text language sql stable security definer set search_path=public as $$
  select owner_name from app_users where user_id = auth.uid() and role = 'owner' and owner_name is not null
  union
  select l.owner_name from owner_links l join app_users a on a.user_id = l.user_id and a.role = 'owner' where l.user_id = auth.uid()
$$;

-- apartmani svih tih vlasnika (koriste ga sva pravila za vlasnika)
create or replace function my_unit_ids() returns setof text language sql stable security definer set search_path=public as $$
  select id from units where data->>'owner' in (select my_owners())
$$;

-- Dodaj: prvi vlasnik postaje glavni, svaki sljedeći se dodaje (ne zamjenjuje)
create or replace function admin_set_owner(p_email text, p_owner text) returns void
language plpgsql security definer set search_path=public as $$
declare uid uuid; cur text; has_row boolean;
begin
  if not is_admin() then raise exception 'samo upravitelj'; end if;
  select id into uid from auth.users where lower(email) = lower(p_email);
  if uid is null then raise exception 'korisnik % nije registriran', p_email; end if;
  if exists(select 1 from app_users where user_id = uid and role = 'admin') then return; end if;
  if p_owner is null or p_owner = '' then
    delete from owner_links where user_id = uid;
    delete from app_users where user_id = uid and role = 'owner';
    return;
  end if;
  select owner_name, true into cur, has_row from app_users where user_id = uid and role = 'owner';
  if has_row is null then insert into app_users(user_id, role, owner_name) values (uid, 'owner', p_owner);
  elsif cur is distinct from p_owner then insert into owner_links values (uid, p_owner) on conflict do nothing;
  end if;
end $$;

-- Ukloni pristup jednom vlasniku (ostali ostaju)
create or replace function admin_remove_owner(p_email text, p_owner text) returns void
language plpgsql security definer set search_path=public as $$
declare uid uuid; cur text; nxt text;
begin
  if not is_admin() then raise exception 'samo upravitelj'; end if;
  select id into uid from auth.users where lower(email) = lower(p_email);
  if uid is null then return; end if;
  select owner_name into cur from app_users where user_id = uid and role = 'owner';
  if cur is not distinct from p_owner then
    select owner_name into nxt from owner_links where user_id = uid order by owner_name limit 1;
    if nxt is null then delete from app_users where user_id = uid and role = 'owner';
    else update app_users set owner_name = nxt where user_id = uid and role = 'owner';
         delete from owner_links where user_id = uid and owner_name = nxt; end if;
  else
    delete from owner_links where user_id = uid and owner_name = p_owner;
  end if;
end $$;

create or replace function admin_list_access() returns table(email text, owner_name text) language sql stable security definer set search_path=public as $$
  select u.email::text, a.owner_name from app_users a join auth.users u on u.id = a.user_id where a.role = 'owner' and is_admin()
  union all
  select u.email::text, l.owner_name from owner_links l join auth.users u on u.id = l.user_id where is_admin()
$$;

revoke execute on function admin_remove_owner(text, text) from public;
grant execute on function my_owners(), admin_remove_owner(text, text) to authenticated;
