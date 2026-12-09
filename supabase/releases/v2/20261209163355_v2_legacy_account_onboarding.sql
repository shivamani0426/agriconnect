-- Let authenticated legacy managers choose one permanent marketplace role.
create table private.v2_legacy_role_choices (
 user_id uuid primary key references public.profiles(id) on delete cascade,
 chosen_role text not null check(chosen_role in ('farmer','customer')),
 chosen_at timestamptz not null default clock_timestamp()
);
alter table private.v2_legacy_role_choices enable row level security;
revoke all on private.v2_legacy_role_choices from public,anon,authenticated,service_role;

create or replace function private.lock_account_role() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if new.account_role is null then raise exception 'Choose one account role'; end if;
 if tg_op='UPDATE' and old.account_role is not null and new.account_role is distinct from old.account_role then
  if old.account_role='manager' and new.id=old.id and exists(
   select from private.v2_legacy_role_choices c where c.user_id=old.id and c.chosen_role=new.account_role
  ) then return new; end if;
  raise exception 'Account role is permanent';
 end if;
 return new;
end $$;

create function private.v2_choose_legacy_role(p_role text) returns text
language plpgsql security definer set search_path='' as $$
declare
 u uuid:=auth.uid();
 current_role_name text;
begin
 if u is null then raise exception 'Sign in to continue'; end if;
 if p_role is null or p_role not in ('farmer','customer') then raise exception 'Choose Farmer or Customer'; end if;
 select p.account_role into current_role_name from public.profiles p where p.id=u for update;
 if current_role_name is distinct from 'manager' then
  if current_role_name=p_role and exists(
   select from private.v2_legacy_role_choices c where c.user_id=u and c.chosen_role=p_role
  ) then return p_role; end if;
  raise exception 'Account role is permanent';
 end if;
 insert into private.v2_legacy_role_choices(user_id,chosen_role) values(u,p_role);
 update public.profiles set account_role=p_role where id=u;
 return p_role;
end $$;

create function public.v2_choose_legacy_role(p_role text) returns text
language sql security invoker set search_path='' as $$
 select private.v2_choose_legacy_role(p_role)
$$;
revoke all on function private.v2_choose_legacy_role(text),public.v2_choose_legacy_role(text)
 from public,anon,authenticated,service_role;
grant execute on function private.v2_choose_legacy_role(text),public.v2_choose_legacy_role(text) to authenticated;

-- Keep the same FPO-scoped read access for converted managers. The legacy write freeze remains in force.
create or replace function private.is_manager(p_fpo uuid) returns boolean
language sql stable security definer set search_path='' as $$
 select (
  coalesce(private.account_role()='manager',false)
  or exists(select from private.v2_legacy_role_choices c where c.user_id=auth.uid())
 ) and exists(
  select from public.memberships where fpo_id=p_fpo and user_id=auth.uid()
   and role='manager' and status='active'
 )
$$;

notify pgrst, 'reload schema';
