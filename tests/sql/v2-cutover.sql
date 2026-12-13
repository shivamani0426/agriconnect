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
\ir ../../supabase/releases/v2/20261209081254_v2_market_navigation.sql
\ir ../../supabase/releases/v2/20261209083349_v2_order_support.sql
\ir ../../supabase/releases/v2/20261209084520_v2_whatsapp_farmer_publishing.sql
\ir ../../supabase/releases/v2/20261209154921_v2_whatsapp_review_pages.sql
\ir ../../supabase/releases/v2/20261209155647_v2_whatsapp_market_language.sql
\ir ../../supabase/releases/v2/20261209160430_v2_whatsapp_custom_quantity.sql
\ir ../../supabase/releases/v2/20261209161237_v2_retire_operator_access.sql
\ir ../../supabase/releases/v2/20261209162214_v2_web_photo_cleanup.sql
\ir ../../supabase/releases/v2/20261209190324_v2_legacy_account_onboarding.sql
\ir ../../supabase/releases/v2/20261209191922_v2_order_activity.sql
\ir ../../supabase/releases/v2/20261209193345_v2_catalogue_grade_filter.sql
\ir ../../supabase/releases/v2/20261212162517_v2_whatsapp_order_identities.sql
\ir ../../supabase/releases/v2/20261212162935_v2_order_empty_lines.sql
\ir ../../supabase/releases/v2/20261212183930_v2_harvest_date_ist.sql
\ir ../../supabase/releases/v2/20261212192317_v2_whatsapp_farmer_inventory.sql
\ir ../../supabase/releases/v2/20261213032537_v2_whatsapp_order_items.sql
\ir ../../supabase/releases/v2/20261213034537_v2_whatsapp_listing_controls.sql
\ir ../../supabase/releases/v2/20261213035225_v2_whatsapp_order_support.sql
\ir ../../supabase/releases/v2/20261213042148_v2_whatsapp_catalogue_search.sql
\ir ../../supabase/releases/v2/20261213042815_v2_whatsapp_farmer_profile.sql
\ir ../../supabase/releases/v2/20261213043533_v2_whatsapp_farmer_rankings.sql
\ir ../../supabase/releases/v2/20261213044121_v2_whatsapp_delivery_timeline.sql
\ir ../../supabase/releases/v2/20261213045359_v2_whatsapp_crop_photo_preview.sql
\ir ../../supabase/releases/v2/20261213050250_v2_whatsapp_checkout_receipt.sql
\ir ../../supabase/releases/v2/20261213113132_v2_whatsapp_cart_conflicts.sql
\ir ../../supabase/releases/v2/20261213115700_v2_save_listing.sql
\ir ../../supabase/releases/v2/20261213140845_v2_whatsapp_cart_edit_conflicts.sql
\ir ../../supabase/releases/v2/20261213142545_v2_whatsapp_cart_previous_page.sql
\ir ../../supabase/releases/v2/20261213143130_v2_stale_order_resolution.sql
\ir ../../supabase/releases/v2/20261213143530_v2_harvest_calendar.sql
\ir ../../supabase/releases/v2/20261213144530_v2_whatsapp_order_history_navigation.sql
\ir ../../supabase/releases/v2/20261213145100_v2_order_issue_activity_time.sql
\ir ../../supabase/releases/v2/20261213145600_v2_whatsapp_cart_page_context.sql
\ir ../../supabase/releases/v2/20261213150400_v2_whatsapp_stale_order_action.sql

savepoint legacy_role_onboarding;
set local role authenticated;
select set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000001',true);
do $$
declare archived_fpo uuid:=(select id from public.fpos where name='Cutover test FPO');
begin
 assert not has_function_privilege('anon','public.v2_choose_legacy_role(text)','EXECUTE');
 assert private.is_manager(archived_fpo);
 begin
  update public.profiles set account_role='farmer' where id=auth.uid();
  raise exception 'A direct profile update bypassed role selection';
 exception when raise_exception then
  if sqlerrm<>'Account role is permanent' then raise; end if;
 end;
 begin
  perform public.v2_choose_legacy_role('manager');
  raise exception 'The retired role was selectable';
 exception when raise_exception then
  if sqlerrm<>'Choose Farmer or Customer' then raise; end if;
 end;
 assert public.v2_choose_legacy_role('farmer')='farmer';
 assert public.v2_choose_legacy_role('farmer')='farmer','A lost response must allow the same choice to retry';
 assert private.account_role()='farmer';
 assert private.is_manager(archived_fpo),'Archived FPO read access was lost';
 assert public.v2_register_seller('Converted farmer') is not null;
 begin
  perform public.v2_choose_legacy_role('customer');
  raise exception 'A second marketplace role was selectable';
 exception when raise_exception then
  if sqlerrm<>'Account role is permanent' then raise; end if;
 end;
end $$;
reset role;
rollback to savepoint legacy_role_onboarding;
set local role authenticated;
select set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000001',true);
do $$ begin
 assert public.v2_choose_legacy_role('customer')='customer';
 assert public.v2_cart()->'lines'='[]'::jsonb;
end $$;
reset role;
rollback to savepoint legacy_role_onboarding;
release savepoint legacy_role_onboarding;

savepoint archived_operator_access;

do $$ begin
 assert not exists(
  select from unnest(array['anon','authenticated','service_role']) role_name
  cross join unnest(array[
   'public.v2_is_operator()', 'private.v2_is_operator()',
   'public.v2_report_listing(uuid,text)', 'private.v2_report_listing(uuid,text)',
   'public.v2_operator_overview()', 'private.v2_operator_overview()',
   'public.v2_operator_decide(uuid,boolean,text)', 'private.v2_operator_decide(uuid,boolean,text)',
   'public.v2_operator_release(uuid,text)', 'private.v2_operator_release(uuid,text)'
  ]) routine
  where has_function_privilege(role_name,routine,'EXECUTE')
 ), 'The retired operator and listing-report endpoints must be inaccessible to application roles';
end $$;

insert into private.v2_operators(user_id) values ('08110000-0000-4000-8000-000000000001');
select set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000001',true);
set local role authenticated;
do $$ begin
 begin
  perform public.v2_operator_overview();
  raise exception 'A historical operator still has application access';
 exception when insufficient_privilege then null;
 end;
end $$;
reset role;
rollback to savepoint archived_operator_access;
release savepoint archived_operator_access;

do $$ begin
 assert (select count(*) from private.v2_legacy_archive) = 1, 'Archive snapshot is missing';
 assert exists(select 1 from public.fpos where name = 'Cutover test FPO'),
   'Legacy FPO was lost';
 assert not has_function_privilege('anon', 'public.v2_checkout(uuid,bigint,text)', 'EXECUTE'),
   'Anonymous users must not be able to check out';
 assert not has_function_privilege('anon','public.v2_search_catalogue(text,uuid,integer)','EXECUTE');
 assert not has_function_privilege('anon','public.v2_search_catalogue(text,uuid,integer,text)','EXECUTE');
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
reset role;
-- Both channels use the Indian calendar even if the connection is on another date.
savepoint harvest_calendar;
do $$
declare market_day date:=(now() at time zone 'Asia/Kolkata')::date;
begin
 perform set_config('TimeZone',case when (now() at time zone 'Pacific/Kiritimati')::date<>market_day
  then 'Pacific/Kiritimati' else 'Etc/GMT+12' end,true);
 assert current_date<>market_day;
 assert private.v2_wa_produce_details('Tomato | 5 | 30 | A | '||market_day) is not null;
 assert private.v2_wa_produce_details('Tomato | 5 | 30 | A | '||(market_day+1)) is null;
 assert public.v2_publish_lot('Harvest date fixture','A',market_day,3000,3,gen_random_uuid()) is not null;
 begin
  perform public.v2_publish_lot('Future harvest fixture','A',market_day+1,3000,3,gen_random_uuid());
  raise exception 'Future harvest was accepted';
 exception when raise_exception then
  if sqlerrm<>'Invalid produce details' then raise; end if;
 end;
end
$$;
rollback to savepoint harvest_calendar;
release savepoint harvest_calendar;
set local role authenticated;
select public.v2_publish_lot('Tomatoes', 'A', current_date, 3000, 3, gen_random_uuid());
select set_config('request.jwt.claim.sub', '08110000-0000-4000-8000-000000000004', true);
select public.v2_register_seller('River farm');
select public.v2_publish_lot('Tomatoes', 'B', current_date, 3000, 3, gen_random_uuid());
do $$
declare lot uuid:=public.v2_publish_lot('Private carrots', 'B', current_date, 3000, 3, gen_random_uuid());
begin
 assert public.v2_save_listing(lot,3200,false,3000,true);
 assert not public.v2_save_listing(lot,3100,true,3000,false),'Stale price overwritten';
 assert not public.v2_save_listing(lot,3100,true,3200,true),'Hidden crop republished';
 perform set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000002',true);
 assert not public.v2_save_listing(lot,3100,true,3200,false),'Other farmer edited crop';
 perform set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000004',true);
 assert public.v2_save_listing(lot,3000,false,3200,false);
end $$;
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
 assert (select count(*) from public.v2_search_catalogue('tomatoes',null,10,'B'))=1;
 assert (select declared_grade from public.v2_search_catalogue('river farm',null,1,'B'))='B';
 assert not exists(select from public.v2_search_catalogue('river farm',null,10,'A'));
 assert not exists(select from public.v2_search_catalogue('private',null,10,'B')), 'A grade filter leaked an unpublished listing';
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
insert into auth.users(id,email) values
 ('08110000-0000-4000-8000-000000000005','cutover-second-buyer@example.test'),
 ('08110000-0000-4000-8000-000000000006','cutover-outsider@example.test');
insert into public.profiles(id,display_name,account_role) values
 ('08110000-0000-4000-8000-000000000005','Second buyer','customer'),
 ('08110000-0000-4000-8000-000000000006','Other buyer','customer');
select set_config('test.support_order',(select o.id::text from private.v2_orders o join private.v2_sellers s on s.id=o.seller_id
 where s.display_name='Cutover test farm'),true);
select set_config('test.support_line',(select id::text from private.v2_order_lines where order_id=current_setting('test.support_order')::uuid),true);
select set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000002',true);
set local role authenticated;
select public.v2_transition(current_setting('test.support_order')::uuid,'accepted');
select public.v2_transition(current_setting('test.support_order')::uuid,'packed');
select public.v2_transition(current_setting('test.support_order')::uuid,'dispatched');
select public.v2_transition(current_setting('test.support_order')::uuid,'arrived');

do $$
declare recorded_events jsonb:=public.v2_order_history(null,null,10)->0->'events';
begin
 assert (select array_agg(e->>'status' order by n) from jsonb_array_elements(recorded_events) with ordinality items(e,n))
  =array['pending','accepted','packed','dispatched','arrived'];
 assert not exists(select from jsonb_array_elements(recorded_events) e where e->>'created_at' is null);
end $$;

select set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000006',true);
do $$ begin
 assert public.v2_order_history(null,null,10)='[]'::jsonb;
 assert not has_table_privilege('authenticated','private.v2_order_events','SELECT');
 begin
  perform public.v2_open_order_dispute(current_setting('test.support_order')::uuid,'not_received','Wrong account');
  raise exception 'Unauthorized buyer opened a dispute';
 exception when raise_exception then
  if sqlerrm<>'Order is unavailable for dispute' then raise; end if;
 end;
 assert not has_function_privilege('anon','public.v2_open_order_dispute(uuid,text,text)','EXECUTE');
 assert not has_table_privilege('authenticated','private.v2_order_disputes','SELECT');
end $$;

select set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000003',true);
select public.v2_open_order_dispute(current_setting('test.support_order')::uuid,'not_received','No parcel arrived');
select public.v2_open_order_dispute(current_setting('test.support_order')::uuid,'not_received','No parcel arrived');
do $$ begin
 begin
  perform public.v2_transition(current_setting('test.support_order')::uuid,'delivered');
  raise exception 'Receipt completed during open issue';
 exception when raise_exception then
  if sqlerrm<>'Receipt is on hold while this order dispute is open' then raise; end if;
 end;
end $$;

select set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000004',true);
do $$ begin
 begin
  perform public.v2_respond_order_dispute(current_setting('test.support_order')::uuid,'Wrong farmer account');
  raise exception 'Unrelated farmer responded to issue';
 exception when raise_exception then
  if sqlerrm<>'Order is unavailable for dispute' then raise; end if;
 end;
 assert not exists(select 1 from jsonb_array_elements(public.v2_order_history(null,null,10)) a
  where a->>'id'=current_setting('test.support_order'));
end $$;

select set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000002',true);
do $$ begin
 assert public.v2_order_history(null,null,10)->0->'dispute'->>'details'='No parcel arrived';
end $$;
select public.v2_respond_order_dispute(current_setting('test.support_order')::uuid,'Initial response from the farmer');

select set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000003',true);
select public.v2_decide_order_response(current_setting('test.support_order')::uuid,false,'Initial response from the farmer');

select set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000002',true);
select public.v2_respond_order_dispute(current_setting('test.support_order')::uuid,'The farmer can arrange another delivery.');

select set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000006',true);
do $$ begin
 begin
  perform public.v2_decide_order_response(current_setting('test.support_order')::uuid,true,'The farmer can arrange another delivery.');
  raise exception 'Unrelated buyer closed an issue';
 exception when raise_exception then
  if sqlerrm<>'Order is unavailable for dispute' then raise; end if;
 end;
end $$;

select set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000003',true);
do $$ begin
 assert exists(select 1 from jsonb_array_elements(public.v2_order_history(null,null,10)) a
  where a->>'id'=current_setting('test.support_order') and a->'dispute'->>'resolution'='The farmer can arrange another delivery.');
 begin
  perform public.v2_decide_order_response(current_setting('test.support_order')::uuid,true,'Initial response from the farmer');
  raise exception 'Buyer accepted a stale response';
 exception when raise_exception then
  if sqlerrm<>'The farmer’s response has changed. Refresh this order.' then raise; end if;
 end;
 begin
  perform public.v2_transition(current_setting('test.support_order')::uuid,'delivered');
  raise exception 'Receipt completed before the response was accepted';
 exception when raise_exception then
  if sqlerrm<>'Receipt is on hold while this order dispute is open' then raise; end if;
 end;
end $$;
select public.v2_decide_order_response(current_setting('test.support_order')::uuid,true,'The farmer can arrange another delivery.');
select public.v2_transition(current_setting('test.support_order')::uuid,'delivered');
select public.v2_review(current_setting('test.support_line')::uuid,4);

reset role;
do $$ begin
 assert (select array_agg(event order by id)=array['opened','responded','reopened','responded','accepted']
 from private.v2_order_dispute_events where order_id=current_setting('test.support_order')::uuid);
 assert (select payment_status='simulated_paid' from private.v2_orders where id=current_setting('test.support_order')::uuid);
end $$;

insert into private.wa_links(user_id,phone)
values ('08110000-0000-4000-8000-000000000003','919000081100'),
       ('08110000-0000-4000-8000-000000000005','919000081101');

do $$
declare
 user_key constant uuid:='08110000-0000-4000-8000-000000000005';
 phone constant text:='919000081101';
 state private.v2_wa_state%rowtype;
 choice bigint;
 mid text;
begin
 assert public.v2_wa_prepare(encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex'),phone,'guide','HI');
 select * into strict state from private.v2_wa_state where user_id=user_key;
 select i into strict choice from jsonb_array_elements(state.actions) with ordinality rows(a,i) where a->>'act'='orders';
 mid:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
 assert public.v2_wa_prepare(mid,phone,'list','ac_menu:'||state.token||':'||choice);
 assert (select reply->>'body' like '%No orders yet.%' from private.wa_relay_outbox where message_hash=mid);
end $$;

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
 for page in 0..26 loop
  select * into strict state from private.v2_wa_state where user_id=buyer;
  select i into strict choice from jsonb_array_elements(state.actions) with ordinality rows(a,i)
   where a->>'act'='orders' and (page=0 or a->>'direction'='next');
  mid:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
  assert public.v2_wa_prepare(mid,phone,'list','ac_menu:'||state.token||':'||choice);
  if page=0 then
   select o.reply into strict reply from private.wa_relay_outbox o where message_hash=mid;
   assert (select count(distinct entry->>'title') from jsonb_array_elements(reply->'list')
           with ordinality items(entry,n) where n<=4)=4,'Same-farm orders should have distinct visible references';
   assert char_length(reply->>'body')<=1024;
   select * into strict state from private.v2_wa_state where user_id=buyer;
   mid:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
   assert public.v2_wa_prepare(mid,phone,'list','ac_menu:'||state.token||':1');
   assert (select o.reply->>'body' like '%#'||left(state.actions->0->>'order',8)||'%' from private.wa_relay_outbox o where message_hash=mid),
    'A historical order with an empty item list must still open';
   mid:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
   assert public.v2_wa_prepare(mid,phone,'guide','HI');
   select * into strict state from private.v2_wa_state where user_id=buyer;
   select i into strict choice from jsonb_array_elements(state.actions) with ordinality rows(a,i) where a->>'act'='orders';
   mid:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
   assert public.v2_wa_prepare(mid,phone,'list','ac_menu:'||state.token||':'||choice);
  end if;
 end loop;
 select * into strict state from private.v2_wa_state where user_id=buyer;
 assert jsonb_array_length(state.actions)=5,'Last WhatsApp page should include Previous page and Home';
 select i,(a->>'order')::uuid into order_index,old_order
 from jsonb_array_elements(state.actions) with ordinality rows(a,i)
 join private.v2_orders o on o.id=(a->>'order')::uuid
 join private.v2_checkouts c on c.id=o.checkout_id
 where c.created_at=transaction_timestamp() and exists(
  select 1 from private.v2_order_lines l where l.order_id=o.id and l.crop='Tomatoes'
 )
 order by i limit 1;
 assert old_order is not null,'Original checkout must remain reachable after paging';
 assert (select created_at=transaction_timestamp() from private.v2_checkouts c
         join private.v2_orders o on o.checkout_id=c.id where o.id=old_order);
 mid:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
 assert public.v2_wa_prepare(mid,phone,'list','ac_menu:'||state.token||':'||order_index);
 select o.reply into strict reply from private.wa_relay_outbox o where message_hash=mid;
 assert reply->>'body' like '%Tomatoes%', 'A paged order beyond the latest 100 must open';
 assert reply->>'body' like '%#'||left(old_order::text,8)||'%';
 assert reply->>'body' like '%Latest update% IST%';
end $$;

-- Repeated purchases by one buyer must not outweigh other verified buyers.
with buyers as (
 select unnest(array[
  '08110000-0000-4000-8000-000000000003'::uuid,
  '08110000-0000-4000-8000-000000000003'::uuid,
  '08110000-0000-4000-8000-000000000003'::uuid,
  '08110000-0000-4000-8000-000000000005'::uuid,
  '08110000-0000-4000-8000-000000000006'::uuid
 ]) as customer
), checkouts as (
 insert into private.v2_checkouts(customer_id,request_id,cart_revision,address)
 select customer,gen_random_uuid(),1,'Rating fixture address' from buyers returning id,customer_id
), orders as (
 insert into private.v2_orders(checkout_id,seller_id,status)
 select c.id,s.id,'delivered' from checkouts c cross join private.v2_sellers s where s.display_name='Cutover test farm'
 returning id,checkout_id
), lines as (
 insert into private.v2_order_lines(order_id,lot_id,crop,grade,seller_name,quantity_kg,price_paise,gross_paise)
 select o.id,l.lot_id,l.crop,l.grade,l.seller_name,1,3000,3000 from orders o
 cross join private.v2_order_lines l where l.id=current_setting('test.support_line')::uuid
 returning id,order_id
)
insert into private.v2_reviews(line_id,stars)
select l.id,case when c.customer_id='08110000-0000-4000-8000-000000000003' then 5 else 1 end
from lines l join orders o on o.id=l.order_id join checkouts c on c.id=o.checkout_id;

select set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000003',true);
set local role authenticated;
do $$
declare
 order_key uuid;
 line_key uuid;
begin
 assert (public.v2_rankings()->'top_rated'->0->>'rating')::numeric=2.25,'Each buyer must contribute one equal rating';
 select (o->>'id')::uuid,(o->'lines'->0->>'id')::uuid into order_key,line_key
 from jsonb_array_elements(public.v2_order_history(transaction_timestamp()+interval '30 seconds',null,100)) o
 where o->'lines'->0->>'stars'='5' limit 1;
 assert order_key is not null;
 perform public.v2_open_order_dispute(order_key,'quality','Quality concern with delivered produce');
 begin
  perform public.v2_review(line_key,5);
  raise exception 'Rating allowed while dispute open';
 exception when raise_exception then
  if sqlerrm<>'Review is on hold while this order dispute is open' then raise; end if;
 end;
 assert (public.v2_rankings()->'top_rated'->0->>'rating')::numeric=2.22,'Open dispute still influenced ranking';
end $$;

reset role;
\ir v2-whatsapp-publishing.sql
\ir v2-whatsapp-order-support.sql
\ir v2-whatsapp-catalogue-search.sql
\ir v2-whatsapp-farmer-profile.sql
\ir v2-whatsapp-farmer-rankings.sql
\ir v2-whatsapp-delivery-timeline.sql
\ir v2-whatsapp-checkout-receipt.sql
\ir v2-whatsapp-cart-conflicts.sql
\ir v2-whatsapp-order-history.sql
\ir v2-cross-channel-journey.sql
\ir v2-web-photo-cleanup.sql
\if :{?restore_rehearsal}
\if :restore_rehearsal
do $$ begin
 if current_database() <> 'agricitest_backup_source' then
  raise exception 'Refusing to retain test fixtures outside the disposable backup source';
 end if;
end $$;
commit;
\else
rollback;
\endif
\else
rollback;
\endif
