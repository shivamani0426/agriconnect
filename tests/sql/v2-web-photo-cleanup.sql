-- Verify the SQL half of the Storage API cleanup against disposable fixtures.
savepoint web_photo_cleanup;

set local role authenticated;
select set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000002',true);
select set_config('test.web_expired_photo',public.v2_begin_web_photo('08490000-0000-4000-8000-000000000001','png'),true);
select set_config('test.web_published_photo',public.v2_begin_web_photo('08490000-0000-4000-8000-000000000002','png'),true);
select set_config('test.web_unmanaged_photo',split_part(current_setting('test.web_expired_photo'),'/',1)||'/08490000-0000-4000-8000-000000000003.png',true);
insert into storage.objects(bucket_id,name) values
 ('v2-produce-photos',current_setting('test.web_expired_photo')),
 ('v2-produce-photos',current_setting('test.web_published_photo')),
 ('v2-produce-photos',current_setting('test.web_unmanaged_photo'));
select public.v2_publish_lot('Web photo retains a listing','A',current_date,3000,2,
 '08490000-0000-4000-8000-000000000002',current_setting('test.web_published_photo'));
do $$ begin
 assert public.v2_begin_web_photo('08490000-0000-4000-8000-000000000002','png')
  =current_setting('test.web_published_photo'),'A lost publish response must remain retryable';
 assert public.v2_publish_lot('Web photo retains a listing','A',current_date,3000,2,
  '08490000-0000-4000-8000-000000000002',current_setting('test.web_published_photo'))
  =(select lot_id from public.v2_my_inventory() where crop='Web photo retains a listing'),
  'A retry of the original request must return its existing listing';
 assert public.v2_begin_web_photo('08490000-0000-4000-8000-000000000001','png')
  =current_setting('test.web_expired_photo'),'An ambiguous upload may retry the same path';
end $$;
reset role;

do $$ begin
 assert not exists(select from private.v2_web_photo_drafts where path=current_setting('test.web_published_photo'));
 assert not has_function_privilege('anon','public.v2_begin_web_photo(uuid,text)','EXECUTE');
 assert not has_table_privilege('authenticated','private.v2_web_photo_drafts','SELECT');
 assert not (current_setting('test.web_expired_photo')=any(public.v2_wa_expired_publish_photos()));
end $$;
update private.v2_web_photo_drafts set expires_at=now()-interval '11 minutes'
 where path=current_setting('test.web_expired_photo');

set local role authenticated;
do $$ begin
 begin
  perform public.v2_publish_lot('Expired web photo','A',current_date,3000,2,
   '08490000-0000-4000-8000-000000000001',current_setting('test.web_expired_photo'));
  raise exception 'An expired photo was published';
 exception when sqlstate 'PZ001' then null;
 end;
end $$;
reset role;

set local role service_role;
do $$
declare paths text[]:=public.v2_wa_expired_publish_photos();
begin
 assert current_setting('test.web_expired_photo')=any(paths);
 assert not (current_setting('test.web_published_photo')=any(paths));
 assert not (current_setting('test.web_unmanaged_photo')=any(paths));
 perform public.v2_wa_forget_publish_photo(current_setting('test.web_expired_photo'));
 assert current_setting('test.web_expired_photo')=any(public.v2_wa_expired_publish_photos()),
  'The cleanup must remain retryable while the Storage object is present';
end $$;
reset role;

-- Test metadata only. The deployed worker deletes the real object through Storage.
delete from storage.objects where bucket_id='v2-produce-photos' and name=current_setting('test.web_expired_photo');
set local role service_role;
select public.v2_wa_forget_publish_photo(current_setting('test.web_expired_photo'));
do $$ begin
 assert not (current_setting('test.web_expired_photo')=any(public.v2_wa_expired_publish_photos()));
end $$;
reset role;

set local role authenticated;
do $$ begin
 begin
  insert into storage.objects(bucket_id,name) values ('v2-produce-photos',current_setting('test.web_expired_photo'));
  raise exception 'A stale retry uploaded to an expired path';
 exception when insufficient_privilege then null;
 end;
end $$;
reset role;

rollback to savepoint web_photo_cleanup;
release savepoint web_photo_cleanup;
