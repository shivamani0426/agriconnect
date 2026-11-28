-- Disposable PostgreSQL integration test. No live customer or farmer data.
begin;
insert into auth.users(id,email) values
 ('080a0000-0000-4000-8000-000000000001','v2-farmer-a@example.test'),
 ('080a0000-0000-4000-8000-000000000002','v2-farmer-b@example.test'),
 ('080a0000-0000-4000-8000-000000000003','v2-customer@example.test'),
 ('080a0000-0000-4000-8000-000000000004','v2-legacy-manager@example.test');
insert into public.profiles(id,display_name,account_role) values
 ('080a0000-0000-4000-8000-000000000001','Private profile A','farmer'),
 ('080a0000-0000-4000-8000-000000000002','Private profile B','farmer'),
 ('080a0000-0000-4000-8000-000000000003','Customer','customer'),
 ('080a0000-0000-4000-8000-000000000004','Legacy manager','manager');
set local role authenticated;
select set_config('request.jwt.claim.sub','080a0000-0000-4000-8000-000000000001',true);
do $$
declare s uuid;l uuid;p text;r uuid:='080a0000-0000-4000-8000-000000000011';
begin
 s:=public.v2_register_seller('Farm A');
 assert s<>auth.uid(),'Public seller id must not be auth id';
 assert public.v2_register_seller('Farm A')=s,'Seller registration is idempotent';
 p:=s::text||'/080a0000-0000-4000-8000-000000000021.jpg';
 insert into storage.objects(bucket_id,name) values('v2-produce-photos',p);
 l:=public.v2_publish_lot('Tomatoes','A',current_date,3000,10,r,p);
 assert public.v2_publish_lot('Tomatoes','A',current_date,3000,10,r,p)=l,'Retry created duplicate stock';
 assert (select count(*) from public.v2_my_inventory())=1,'Expected one lot';
 begin perform public.v2_publish_lot('Tomatoes','A',current_date,3000,11,r,p);raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
 begin perform public.v2_publish_lot('Tomatoes','A',current_date,3000,'NaN'::numeric,gen_random_uuid());raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
 perform set_config('test.v2_lot_a',l::text,true);
 perform set_config('test.v2_photo_a',p,true);
end $$;
select set_config('request.jwt.claim.sub','080a0000-0000-4000-8000-000000000002',true);
do $$
declare l uuid;
begin
 perform public.v2_register_seller('Farm B');
 l:=public.v2_publish_lot('Tomatoes','A',current_date,3500,20,gen_random_uuid());
 assert (select count(*) from public.v2_my_inventory())=1,'Foreign inventory leaked';
 begin perform public.v2_set_listing(current_setting('test.v2_lot_a')::uuid,1,false);raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
 begin insert into storage.objects(bucket_id,name) values('v2-produce-photos',split_part(current_setting('test.v2_photo_a'),'/',1)||'/080a0000-0000-4000-8000-000000000022.jpg');raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
 begin perform public.v2_publish_lot('Stolen photo','A',current_date,100,1,gen_random_uuid(),current_setting('test.v2_photo_a'));raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
 perform set_config('test.v2_lot_b',l::text,true);
end $$;
select set_config('request.jwt.claim.sub','080a0000-0000-4000-8000-000000000003',true);
do $$
begin
 assert (select count(*) from public.v2_catalogue() where crop='Tomatoes')=2,'Shared catalogue must preserve both sellers';
 assert (select sum(available_kg) from public.v2_catalogue() where crop='Tomatoes')=30,'Stock mismatch';
 assert (select count(distinct seller_id) from public.v2_catalogue() where crop='Tomatoes')=2,'Seller identities merged';
 assert (select count(*) from public.v2_catalogue(null,1))=1,'Pagination limit ignored';
 assert (select count(*) from public.v2_catalogue((select lot_id from public.v2_catalogue(null,1)),1))=1,'Cursor failed';
 assert (select count(*) from public.v2_my_inventory())=0,'Customer inventory access';
 assert public.v2_photo_path(current_setting('test.v2_lot_a')::uuid)=current_setting('test.v2_photo_a'),'Published photo resolution failed';
 assert (select count(*) from storage.objects where bucket_id='v2-produce-photos')=1,'Customer cannot view published photo';
 begin perform public.v2_register_seller('Fake seller');raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
 begin perform public.v2_publish_lot('Fake','A',current_date,1,1,gen_random_uuid());raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
 begin perform public.v2_set_listing(current_setting('test.v2_lot_a')::uuid,1,false);raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','080a0000-0000-4000-8000-000000000004',true);
do $$ begin
 assert (select count(*) from public.v2_catalogue())=0,'Legacy manager has direct marketplace access';
 begin perform public.v2_register_seller('Legacy manager');raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','080a0000-0000-4000-8000-000000000001',true);
select public.v2_set_listing(current_setting('test.v2_lot_a')::uuid,3200,false);
do $$ begin
 assert (select price_paise_per_kg from public.v2_my_inventory())=3200,'Owner price update failed';
 assert (select count(*) from public.v2_my_inventory())=1,'Unpublishing deleted inventory';
end $$;
select set_config('request.jwt.claim.sub','080a0000-0000-4000-8000-000000000003',true);
do $$ begin
 assert (select count(*) from public.v2_catalogue())=1,'Hidden stock still public';
 assert public.v2_photo_path(current_setting('test.v2_lot_a')::uuid) is null,'Hidden photo exposed';
 assert (select count(*) from storage.objects where bucket_id='v2-produce-photos')=0,'Hidden photo storage readable';
end $$;
reset role;
do $$ begin
 assert not has_table_privilege('authenticated','private.v2_lots','SELECT'),'Direct table access';
 assert not has_function_privilege('anon','public.v2_catalogue(uuid,integer)','EXECUTE'),'Anonymous catalogue access';
 assert (select count(*) from private.v2_lots)=2,'Unexpected stock duplication';
 assert not exists(select 1 from private.v2_lots where total_kg<>available_kg+reserved_kg+delivered_kg),'Stock conservation failed';
end $$;
rollback;
\echo PASS 08A: farmer ownership, shared stock projection, role isolation, retry safety, private photos, unpublishing and conservation
