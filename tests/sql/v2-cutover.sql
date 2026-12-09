-- Use the same disposable legacy schema as the preceding commerce tests.
begin;

insert into auth.users(id, email) values
 ('08110000-0000-4000-8000-000000000001', 'cutover-manager@example.test'),
 ('08110000-0000-4000-8000-000000000002', 'cutover-farmer@example.test'),
 ('08110000-0000-4000-8000-000000000003', 'cutover-customer@example.test'),
 ('08110000-0000-4000-8000-000000000004', 'cutover-new-account@example.test');

insert into public.profiles(id, display_name, account_role) values
 ('08110000-0000-4000-8000-000000000001', 'Legacy manager', 'manager'),
 ('08110000-0000-4000-8000-000000000002', 'Farmer', 'farmer'),
 ('08110000-0000-4000-8000-000000000003', 'Customer', 'customer');

set local role authenticated;
select set_config('request.jwt.claim.sub', '08110000-0000-4000-8000-000000000001', true);
select public.create_fpo('Cutover test FPO', 'Test');
reset role;

\ir ../../supabase/releases/v2/20261128180851_agriconnect_v2_prepare_locked.sql

do $$ begin
 assert not has_function_privilege('authenticated', 'public.v2_checkout(uuid,bigint,text)', 'EXECUTE'),
   'Preparation must leave checkout locked';
end $$;

\ir ../../supabase/releases/v2/20261128181123_agriconnect_v2_archive_and_activate_fresh.sql

do $$ begin
 assert (select count(*) from private.v2_legacy_archive) = 1, 'Archive snapshot is missing';
 assert exists(select 1 from public.fpos where name = 'Cutover test FPO'),
   'Legacy FPO was lost';
 assert not has_function_privilege('anon', 'public.v2_checkout(uuid,bigint,text)', 'EXECUTE'),
   'Anonymous users must not be able to check out';
 begin
   update public.fpos set name = 'Unexpected write' where name = 'Cutover test FPO';
   raise exception 'Legacy inventory workflow is writable';
 exception when raise_exception then
   if sqlerrm <> 'Legacy marketplace archived; use AgriConnect 2.0' then raise; end if;
 end;
 begin
   insert into public.profiles(id, display_name, account_role)
   values ('08110000-0000-4000-8000-000000000004', 'New manager', 'manager');
   raise exception 'Manager registration is still open';
 exception when raise_exception then
   if sqlerrm <> 'New FPO manager accounts are disabled' then raise; end if;
 end;
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub', '08110000-0000-4000-8000-000000000002', true);
select public.v2_register_seller('Cutover test farm');
select public.v2_publish_lot('Tomatoes', 'A', current_date, 3000, 3, gen_random_uuid());
select set_config('request.jwt.claim.sub', '08110000-0000-4000-8000-000000000003', true);

do $$
declare
 lot uuid;
 cart_revision bigint;
begin
 select lot_id into strict lot from public.v2_catalogue(null, 10);
 select (public.v2_cart()->>'revision')::bigint into cart_revision;
 perform public.v2_cart_set(lot, 1, 3000, cart_revision);
 select (public.v2_cart()->>'revision')::bigint into cart_revision;
 perform public.v2_checkout(gen_random_uuid(), cart_revision, 'Test delivery address');
 assert jsonb_array_length(public.v2_orders(null, 10)) = 1, 'Direct checkout produced no order';
end $$;

rollback;
