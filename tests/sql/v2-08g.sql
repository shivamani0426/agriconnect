begin;
insert into auth.users(id,email) values('080e0000-0000-4000-8000-000000000001','seller@example.test'),('080e0000-0000-4000-8000-000000000002','buyer@example.test');
insert into public.profiles(id,display_name,account_role) values('080e0000-0000-4000-8000-000000000001','Farm A','farmer'),('080e0000-0000-4000-8000-000000000002','Buyer A','customer');
insert into private.wa_links(user_id,phone) values('080e0000-0000-4000-8000-000000000001','919000008001'),('080e0000-0000-4000-8000-000000000002','919000008002');
create function pg_temp.wa_step(p_phone text,p_action text,p_route text default 'list',p_text text default null) returns jsonb language plpgsql as $$
declare s private.v2_wa_state%rowtype;i bigint;mid text:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');cmd text;r jsonb;
begin
 if p_route in ('list','button') then
  select st.* into s from private.v2_wa_state st join private.wa_links w on w.user_id=st.user_id where w.phone=p_phone;
  select n into i from jsonb_array_elements(s.actions) with ordinality a(x,n) where x->>'act'=p_action limit 1;
  assert i is not null,'Missing action '||p_action;
  cmd:=case when p_route='list' then 'ac_menu:'||s.token||':'||i else (case when i=1 then 'ac_confirm:' else 'ac_cancel:' end)||s.token end;
 else cmd:=p_text;end if;
 assert public.v2_wa_prepare(mid,p_phone,p_route,cmd);
 assert not public.v2_wa_prepare(mid,p_phone,p_route,cmd),'Duplicate receipt accepted';
 select reply into r from private.wa_relay_outbox where message_hash=mid;
 assert r is not null;
 return r;
end $$;
select set_config('request.jwt.claim.sub','080e0000-0000-4000-8000-000000000001',true);
do $$ declare s uuid;path text;l uuid;begin
 s:=public.v2_register_seller('Farm A');path:=s||'/080e0000-0000-4000-8000-000000000003.jpg';
 insert into storage.objects(bucket_id,name) values('v2-produce-photos',path);
 l:=public.v2_publish_lot('Tomatoes','A',current_date,3000,10,gen_random_uuid(),path);
 perform set_config('test.wa_lot',l::text,true);
end $$;
select set_config('request.jwt.claim.sub','080e0000-0000-4000-8000-000000000002',true);
do $$ declare r jsonb;begin
 assert not has_function_privilege('authenticated','public.v2_wa_prepare(text,text,text,text)','EXECUTE');
 r:=pg_temp.wa_step('919000008002','','guide','HI');assert r?'list';
 r:=pg_temp.wa_step('919000008002','browse');assert r?'list';
 r:=pg_temp.wa_step('919000008002','product');assert r?'buttons' and r?'photo_lot';assert r->>'body' like '%Farm A%';
 assert public.v2_wa_photo('919000008002',current_setting('test.wa_lot')::uuid) is not null;
 assert public.v2_wa_photo('919000008001',current_setting('test.wa_lot')::uuid) is null;
 r:=pg_temp.wa_step('919000008002','quantity','button');assert r?'list';
 r:=pg_temp.wa_step('919000008002','setqty');assert jsonb_array_length(public.v2_cart()->'lines')=1;
 r:=pg_temp.wa_step('919000008002','address');assert r?'buttons';
 r:=pg_temp.wa_step('919000008002','cart','button');assert r?'list';
 r:=pg_temp.wa_step('919000008002','address');assert r?'buttons';
 r:=pg_temp.wa_step('919000008002','','guide','Demo delivery address');assert r?'buttons';
 r:=pg_temp.wa_step('919000008002','confirm','button');assert jsonb_array_length(public.v2_orders(null,50))=1;
 assert jsonb_array_length(public.v2_cart()->'lines')=0;
 r:=pg_temp.wa_step('919000008002','order');assert r?'list';
 r:=pg_temp.wa_step('919000008002','cancelcheck');assert r?'buttons';
 r:=pg_temp.wa_step('919000008002','transition','button');assert (public.v2_orders(null,50)->0->>'status')='cancelled';
 assert (select available_kg from public.v2_catalogue() where lot_id=current_setting('test.wa_lot')::uuid)=10;
 assert (select count(*) from private.v2_checkouts where customer_id=auth.uid())=1;
end $$;
-- Test a cart spanning more than one native WhatsApp menu.
do $$
declare r jsonb; old_action text; mid text; l uuid; n integer; rev bigint;
begin
 perform set_config('request.jwt.claim.sub','080e0000-0000-4000-8000-000000000001',true);
 for n in 1..6 loop
  l:=public.v2_publish_lot('Cart item '||n,'A',current_date,1000,10,gen_random_uuid());
  perform set_config('request.jwt.claim.sub','080e0000-0000-4000-8000-000000000002',true);
  rev:=(public.v2_cart()->>'revision')::bigint;
  perform public.v2_cart_set(l,1,1000,rev);
  perform set_config('request.jwt.claim.sub','080e0000-0000-4000-8000-000000000001',true);
 end loop;
 perform set_config('request.jwt.claim.sub','080e0000-0000-4000-8000-000000000002',true);
 r:=pg_temp.wa_step('919000008002','','guide','HI');
 r:=pg_temp.wa_step('919000008002','cart');
 assert r->>'body' like '%6 items%','Cart count missing';
 assert (r->>'body') like '%Subtotal: ₹60%','Full subtotal missing';
 r:=pg_temp.wa_step('919000008002','cart');
 assert (r->>'body') like '%6 items%','Second page lost total count';
 assert jsonb_array_length(r->'list')=4,'Second page should have two products, checkout and home';
 r:=pg_temp.wa_step('919000008002','cartitem');
 old_action:=r->'buttons'->1->>'id';
 r:=pg_temp.wa_step('919000008002','remove','button');
 assert jsonb_array_length(public.v2_cart()->'lines')=5;
 mid:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
 assert public.v2_wa_prepare(mid,'919000008002','button',old_action);
 assert jsonb_array_length(public.v2_cart()->'lines')=5,'Stale tap removed another line';
end $$;
rollback;
\echo PASS 08G: photo card, opaque taps, shared cart, checkout and cancellation
