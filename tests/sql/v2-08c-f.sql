begin;
insert into auth.users(id,email) values
 ('080d0000-0000-4000-8000-000000000001','a@example.test'),
 ('080d0000-0000-4000-8000-000000000002','b@example.test'),
 ('080d0000-0000-4000-8000-000000000003','c@example.test'),
 ('080d0000-0000-4000-8000-000000000004','d@example.test');
insert into public.profiles(id,display_name,account_role) values
 ('080d0000-0000-4000-8000-000000000001','A','farmer'),
 ('080d0000-0000-4000-8000-000000000002','B','farmer'),
 ('080d0000-0000-4000-8000-000000000003','C','customer'),
 ('080d0000-0000-4000-8000-000000000004','D','customer');
set local role authenticated;
select set_config('request.jwt.claim.sub','080d0000-0000-4000-8000-000000000001',true);
select public.v2_register_seller('Direct Farm A');
select set_config('test.lot_a',public.v2_publish_lot('Tomatoes','A',current_date,3000,10,gen_random_uuid())::text,true);
select set_config('request.jwt.claim.sub','080d0000-0000-4000-8000-000000000002',true);
select public.v2_register_seller('Direct Farm B');
select set_config('test.lot_b',public.v2_publish_lot('Carrots','B',current_date,4000,5,gen_random_uuid())::text,true);
select set_config('request.jwt.claim.sub','080d0000-0000-4000-8000-000000000003',true);
do $$
declare a uuid:=current_setting('test.lot_a')::uuid;b uuid:=current_setting('test.lot_b')::uuid;c uuid;r uuid:=gen_random_uuid();o jsonb;
begin
 perform public.v2_cart_set(a,2,3000,0);
 begin perform public.v2_cart_set(b,2,4000,0);raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
 perform public.v2_cart_set(b,2,4000,1);
 assert jsonb_array_length(public.v2_cart()->'lines')=2;
 c:=public.v2_checkout(r,2,'Demo address only');
 assert public.v2_checkout(r,2,'Demo address only')=c;
 assert jsonb_array_length(public.v2_cart()->'lines')=0;
 o:=public.v2_orders(null,50);
 assert jsonb_array_length(o)=2;
 perform set_config('test.order_a',(select x->>'id' from jsonb_array_elements(o) x where x->>'seller_name'='Direct Farm A'),true);
 perform set_config('test.order_b',(select x->>'id' from jsonb_array_elements(o) x where x->>'seller_name'='Direct Farm B'),true);
 perform set_config('test.line_a',(select x->'lines'->0->>'id' from jsonb_array_elements(o) x where x->>'seller_name'='Direct Farm A'),true);
 begin perform public.v2_review(current_setting('test.line_a')::uuid,5);raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
 perform public.v2_transition(current_setting('test.order_b')::uuid,'cancelled');
 perform public.v2_transition(current_setting('test.order_b')::uuid,'cancelled');
 assert (select available_kg from public.v2_catalogue() where lot_id=b)=5;
end $$;
select set_config('request.jwt.claim.sub','080d0000-0000-4000-8000-000000000004',true);
do $$ begin
 assert jsonb_array_length(public.v2_orders(null,50))=0;
 begin perform public.v2_transition(current_setting('test.order_a')::uuid,'cancelled');raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','080d0000-0000-4000-8000-000000000002',true);
do $$ begin
 assert jsonb_array_length(public.v2_orders(null,50))=1;
 begin perform public.v2_transition(current_setting('test.order_a')::uuid,'accepted');raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','080d0000-0000-4000-8000-000000000001',true);
do $$ declare o uuid:=current_setting('test.order_a')::uuid;
begin
 assert jsonb_array_length(public.v2_orders(null,50))=1;
 perform public.v2_transition(o,'accepted');perform public.v2_transition(o,'packed');perform public.v2_transition(o,'dispatched');perform public.v2_transition(o,'arrived');
 begin perform public.v2_transition(o,'delivered');raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
 assert (public.v2_earnings()->>'pending_paise')::bigint=6000;
end $$;
select set_config('request.jwt.claim.sub','080d0000-0000-4000-8000-000000000003',true);
select public.v2_transition(current_setting('test.order_a')::uuid,'delivered');
select public.v2_review(current_setting('test.line_a')::uuid,5);
select public.v2_review(current_setting('test.line_a')::uuid,5);
do $$ begin
 assert jsonb_array_length(public.v2_rankings()->'top_selling')=1;
 assert jsonb_array_length(public.v2_rankings()->'top_rated')=0;
 begin perform public.v2_review(current_setting('test.line_a')::uuid,1);raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','080d0000-0000-4000-8000-000000000001',true);
do $$ begin assert (public.v2_earnings()->>'delivered_paise')::bigint=6000;end $$;
reset role;
do $$ begin
 assert (select count(*) from private.v2_checkouts)=1;
 assert (select count(*) from private.v2_orders)=2;
 assert (select count(*) from private.v2_reviews)=1;
 assert (select delivered_kg from private.v2_lots where id=current_setting('test.lot_a')::uuid)=2;
 assert (select available_kg from private.v2_lots where id=current_setting('test.lot_b')::uuid)=5;
 assert not exists(select 1 from private.v2_lots where total_kg<>available_kg+reserved_kg+delivered_kg);
 assert not exists(select 1 from private.v2_orders where gross_paise<>farmer_paise+platform_paise);
end $$;
rollback;
\echo PASS 08C-F: multi-farmer checkout, stale cart, retry, authorization, cancellation, delivery, earnings and review eligibility
