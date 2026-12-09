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
\ir ../../supabase/releases/v2/20261209080714_v2_market_navigation.sql

do $$ begin
 assert (select count(*) from private.v2_legacy_archive) = 1, 'Archive snapshot is missing';
 assert exists(select 1 from public.fpos where name = 'Cutover test FPO'),
   'Legacy FPO was lost';
 assert not has_function_privilege('anon', 'public.v2_checkout(uuid,bigint,text)', 'EXECUTE'),
   'Anonymous users must not be able to check out';
 assert not has_function_privilege('anon','public.v2_search_catalogue(text,uuid,integer)','EXECUTE');
 assert not has_function_privilege('anon','public.v2_order_history(timestamptz,uuid,integer)','EXECUTE');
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

insert into public.profiles(id, display_name, account_role)
values ('08110000-0000-4000-8000-000000000004', 'Second farmer', 'farmer');

set local role authenticated;
select set_config('request.jwt.claim.sub', '08110000-0000-4000-8000-000000000002', true);
select public.v2_register_seller('Cutover test farm');
select public.v2_publish_lot('Tomatoes', 'A', current_date, 3000, 3, gen_random_uuid());
select set_config('request.jwt.claim.sub', '08110000-0000-4000-8000-000000000004', true);
select public.v2_register_seller('River farm');
select public.v2_publish_lot('Tomatoes', 'B', current_date, 3000, 3, gen_random_uuid());
select public.v2_set_listing(public.v2_publish_lot('Private carrots', 'B', current_date, 3000, 3, gen_random_uuid()), 3000, false);
select set_config('request.jwt.claim.sub', '08110000-0000-4000-8000-000000000003', true);

do $$
declare
 lot uuid;
 cart_revision bigint;
 first_lot uuid;
 order_one jsonb;
 order_two jsonb;
 before_time timestamptz;
 after_id uuid;
begin
 select lot_id into strict first_lot from public.v2_search_catalogue('  TOMATOES  ',null,1);
 assert (select count(*) from public.v2_search_catalogue('tomatoes',first_lot,1)) = 1;
 assert (select count(*) from public.v2_search_catalogue('river farm',null,10)) = 1;
 assert not exists(select 1 from public.v2_search_catalogue('%',null,10)), 'Search should treat % literally';
 assert not exists(select 1 from public.v2_search_catalogue('private',null,10)), 'Unpublished listing leaked';
 for lot in select lot_id from public.v2_catalogue(null,10) loop
  select (public.v2_cart()->>'revision')::bigint into cart_revision;
  perform public.v2_cart_set(lot, 1, 3000, cart_revision);
 end loop;
 select (public.v2_cart()->>'revision')::bigint into cart_revision;
 perform public.v2_checkout(gen_random_uuid(), cart_revision, 'Test delivery address');
 assert jsonb_array_length(public.v2_orders(null,10)) = 2, 'Direct checkout did not produce one order per farmer';
 order_one:=public.v2_order_history(null,null,1)->0;
 before_time:=(order_one->>'created_at')::timestamptz;
 after_id:=(order_one->>'id')::uuid;
 order_two:=public.v2_order_history(before_time,after_id,1)->0;
 assert order_two->>'created_at'=order_one->>'created_at', 'Orders should share the checkout timestamp';
 assert (order_two->>'id')::uuid>after_id, 'Same-time order was repeated or skipped';
 assert public.v2_order_history(before_time,(order_two->>'id')::uuid,1)='[]'::jsonb;
 assert jsonb_array_length(public.v2_orders(before_time,10))=2, 'Legacy inclusive cursor changed';
end $$;

select set_config('request.jwt.claim.sub', '08110000-0000-4000-8000-000000000002', true);
do $$ begin
 assert jsonb_array_length(public.v2_order_history(null,null,10))=1, 'Farmer can only see their own order';
 assert public.v2_order_history(null,null,10)->0->>'seller_name'='Cutover test farm';
end $$;

reset role;
insert into private.wa_links(user_id,phone)
values ('08110000-0000-4000-8000-000000000003','919000081100');

-- Put the existing checkout beyond the first 100 results.
with history as (
 insert into private.v2_checkouts(customer_id,request_id,cart_revision,address,created_at)
 select '08110000-0000-4000-8000-000000000003',gen_random_uuid(),1,'Test fixture address',
        transaction_timestamp()+interval '1 minute'
 from generate_series(1,105)
 returning id
)
insert into private.v2_orders(checkout_id,seller_id,status)
select history.id,s.id,'delivered' from history
cross join private.v2_sellers s where s.display_name='Cutover test farm';

do $$
declare
 buyer constant uuid:='08110000-0000-4000-8000-000000000003';
 phone constant text:='919000081100';
 mid text;
 state private.v2_wa_state%rowtype;
 choice bigint;
 reply jsonb;
 old_order uuid;
 order_index integer;
begin
 mid:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
 assert public.v2_wa_prepare(mid,phone,'guide','HI');
 for page in 0..21 loop
  select * into strict state from private.v2_wa_state where user_id=buyer;
  select i into strict choice from jsonb_array_elements(state.actions) with ordinality rows(a,i)
   where a->>'act'='orders';
  mid:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
  assert public.v2_wa_prepare(mid,phone,'list','ac_menu:'||state.token||':'||choice);
 end loop;
 select * into strict state from private.v2_wa_state where user_id=buyer;
 assert jsonb_array_length(state.actions)=3,'Last WhatsApp page should have both old orders and Home';
 order_index:=1;
 old_order:=(state.actions->0->>'order')::uuid;
 assert (select created_at=transaction_timestamp() from private.v2_checkouts c
         join private.v2_orders o on o.checkout_id=c.id where o.id=old_order);
 mid:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
 assert public.v2_wa_prepare(mid,phone,'list','ac_menu:'||state.token||':'||order_index);
 select o.reply into strict reply from private.wa_relay_outbox o where message_hash=mid;
 assert reply->>'body' like '%Tomatoes%', 'A paged order beyond the latest 100 must open';
end $$;

rollback;
