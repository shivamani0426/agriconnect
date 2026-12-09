-- Confirm restored functions, permissions and triggers using fixture accounts.
begin;

select set_config('test.restore_order',(
 select o.id::text from private.v2_orders o
 join private.v2_order_disputes d on d.order_id=o.id
 where d.status='resolved'
),true);
select set_config('test.restore_checkout_time',(
 select c.created_at::text from private.v2_orders o
 join private.v2_checkouts c on c.id=o.checkout_id
 where o.id=current_setting('test.restore_order')::uuid
),true);

do $$ begin
 assert current_setting('test.restore_order') <> '', 'Resolved dispute missing';
 assert not has_function_privilege('anon','public.v2_order_history(timestamptz,uuid,integer)','EXECUTE');
 assert not has_table_privilege('authenticated','private.v2_order_dispute_events','SELECT');
 assert has_function_privilege('service_role','public.v2_wa_claim_publish_photo(text,text,text,text)','EXECUTE');
 assert not has_function_privilege('authenticated','public.v2_wa_claim_publish_photo(text,text,text,text)','EXECUTE');
 assert exists(select 1 from private.v2_lots where crop='Turnips' and photo_path is not null);
 begin
  update public.fpos set name='Unexpected change';
  raise exception 'Restored legacy archive permits writes';
 exception when raise_exception then
  if sqlerrm<>'Legacy marketplace archived; use AgriConnect 2.0' then raise; end if;
 end;
end $$;

set local role authenticated;
select set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000002',true);
do $$ begin
 assert exists(select 1 from public.v2_my_inventory() where crop='Turnips' and total_kg=2.5);
 assert exists(select 1 from jsonb_array_elements(public.v2_order_history(current_setting('test.restore_checkout_time')::timestamptz,null,100)) o
  where o->>'id'=current_setting('test.restore_order') and o->'dispute'->>'status'='resolved');
end $$;

select set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000006',true);
do $$ begin
 assert not exists(select 1 from jsonb_array_elements(public.v2_order_history(current_setting('test.restore_checkout_time')::timestamptz,null,100)) o
  where o->>'id'=current_setting('test.restore_order'));
end $$;

rollback;
