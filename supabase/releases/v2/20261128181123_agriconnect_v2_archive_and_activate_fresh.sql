-- Fresh marketplace cutover: legacy rows remain in their original tables.
lock table public.fpos, public.memberships, public.harvests, public.inventory_lots, public.orders, public.order_allocations, public.order_events in access exclusive mode;
do $$begin
 if exists(select 1 from public.orders where status not in ('cancelled','delivered')) or exists(select 1 from public.inventory_lots where reserved_kg<>0) then raise exception 'Cutover refused: unresolved legacy orders or stock reservations';end if;
 if exists(select 1 from private.v2_lots) or exists(select 1 from private.v2_orders) then raise exception 'Cutover refused: direct marketplace is not empty';end if;
end$$;
create table private.v2_legacy_archive (
 singleton boolean primary key default true check(singleton),
 archived_at timestamptz not null default clock_timestamp(),
 legacy_orders bigint not null, legacy_lots bigint not null, legacy_available_kg numeric not null,
 legacy_pending_harvests bigint not null
);
alter table private.v2_legacy_archive enable row level security;
revoke all on private.v2_legacy_archive from public,anon,authenticated,service_role;
insert into private.v2_legacy_archive(legacy_orders,legacy_lots,legacy_available_kg,legacy_pending_harvests)
select (select count(*) from public.orders),(select count(*) from public.inventory_lots),(select coalesce(sum(available_kg),0) from public.inventory_lots),(select count(*) from public.harvests where status='pending');
create function private.v2_reject_legacy_write() returns trigger language plpgsql set search_path='' as $$begin raise exception 'Legacy marketplace archived; use AgriConnect 2.0';end$$;
revoke all on function private.v2_reject_legacy_write() from public,anon,authenticated,service_role;
create trigger v2_legacy_read_only before insert or update or delete or truncate on public.fpos for each statement execute function private.v2_reject_legacy_write();
create trigger v2_legacy_read_only before insert or update or delete or truncate on public.memberships for each statement execute function private.v2_reject_legacy_write();
create trigger v2_legacy_read_only before insert or update or delete or truncate on public.harvests for each statement execute function private.v2_reject_legacy_write();
create trigger v2_legacy_read_only before insert or update or delete or truncate on public.inventory_lots for each statement execute function private.v2_reject_legacy_write();
create trigger v2_legacy_read_only before insert or update or delete or truncate on public.orders for each statement execute function private.v2_reject_legacy_write();
create trigger v2_legacy_read_only before insert or update or delete or truncate on public.order_allocations for each statement execute function private.v2_reject_legacy_write();
create trigger v2_legacy_read_only before insert or update or delete or truncate on public.order_events for each statement execute function private.v2_reject_legacy_write();
create function private.v2_reject_new_manager() returns trigger language plpgsql set search_path='' as $$begin
 if new.account_role='manager' and (tg_op='INSERT' or old.account_role is distinct from 'manager') then raise exception 'New FPO manager accounts are disabled';end if;
 return new;
end$$;
revoke all on function private.v2_reject_new_manager() from public,anon,authenticated,service_role;
create trigger v2_disable_new_manager before insert or update of account_role on public.profiles for each row execute function private.v2_reject_new_manager();
grant execute on function private.v2_register_seller(text),private.v2_publish_lot(text,text,date,integer,numeric,uuid,text),private.v2_set_listing(uuid,integer,boolean),private.v2_my_inventory(),private.v2_catalogue(uuid,integer),private.v2_photo_path(uuid),private.v2_can_read_photo(text),private.v2_owns_photo_namespace(text),public.v2_register_seller(text),public.v2_publish_lot(text,text,date,integer,numeric,uuid,text),public.v2_set_listing(uuid,integer,boolean),public.v2_my_inventory(),public.v2_catalogue(uuid,integer),public.v2_photo_path(uuid) to authenticated;
grant execute on function private.v2_my_seller(),public.v2_my_seller() to authenticated;
grant execute on function private.v2_cart(),public.v2_cart() to authenticated;
grant execute on function private.v2_cart_set(uuid,numeric,integer,bigint),public.v2_cart_set(uuid,numeric,integer,bigint) to authenticated;
grant execute on function private.v2_checkout(uuid,bigint,text),public.v2_checkout(uuid,bigint,text) to authenticated;
grant execute on function private.v2_transition(uuid,text),public.v2_transition(uuid,text) to authenticated;
grant execute on function private.v2_orders(timestamptz,integer),public.v2_orders(timestamptz,integer) to authenticated;
grant execute on function private.v2_review(uuid,integer),public.v2_review(uuid,integer) to authenticated;
grant execute on function private.v2_rankings(),public.v2_rankings() to authenticated;
grant execute on function private.v2_earnings(),public.v2_earnings() to authenticated;
grant execute on function public.v2_wa_invite_status(),private.v2_wa_invite_status() to authenticated;
grant execute on function public.v2_is_operator(),private.v2_is_operator() to authenticated;
grant execute on function public.v2_report_listing(uuid,text),private.v2_report_listing(uuid,text) to authenticated;
grant execute on function public.v2_operator_overview(),private.v2_operator_overview() to authenticated;
grant execute on function public.v2_operator_decide(uuid,boolean,text),private.v2_operator_decide(uuid,boolean,text) to authenticated;
grant execute on function public.v2_operator_release(uuid,text),private.v2_operator_release(uuid,text) to authenticated;
