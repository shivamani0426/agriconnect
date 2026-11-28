begin;
insert into auth.users(id,email) values('080f0000-0000-4000-8000-000000000001','farmer@example.test'),('080f0000-0000-4000-8000-000000000002','buyer@example.test'),('080f0000-0000-4000-8000-000000000003','operator@example.test');
insert into public.profiles(id,display_name,account_role) values('080f0000-0000-4000-8000-000000000001','Farm A','farmer'),('080f0000-0000-4000-8000-000000000002','Buyer','customer'),('080f0000-0000-4000-8000-000000000003','Operator','customer');
insert into private.v2_operators(user_id) values('080f0000-0000-4000-8000-000000000003');
select set_config('request.jwt.claim.sub','080f0000-0000-4000-8000-000000000001',true);
select public.v2_register_seller('Farm A');
select set_config('test.lot',public.v2_publish_lot('Test tomatoes','A',current_date,3000,10,gen_random_uuid())::text,true);
set local role authenticated;
select set_config('request.jwt.claim.sub','080f0000-0000-4000-8000-000000000002',true);
do $$begin
 assert not public.v2_is_operator();
 assert not has_function_privilege('authenticated','public.v2_wa_invite_take(text)','EXECUTE');
 begin perform public.v2_operator_overview();raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
 begin perform public.v2_wa_invite('919000008003',false);raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
 assert public.v2_wa_invite('919000008003',true)->>'state'='queued';
 assert public.v2_wa_invite_status()='queued';
 begin perform public.v2_wa_invite('919000008003',true);raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
 perform public.v2_report_listing(current_setting('test.lot')::uuid,'wrong_photo');
 perform public.v2_report_listing(current_setting('test.lot')::uuid,'wrong_photo');
end$$;
reset role;
set local role service_role;
do $$declare q jsonb;begin
 assert public.v2_wa_invite_take('919000008009') is null;
 q:=public.v2_wa_invite_take('919000008003');assert q is not null;
 assert public.v2_wa_invite_take('919000008003') is null;
 assert public.wa_redeem('919000008009',(q->>'code')::uuid)='invalid';
 perform public.v2_wa_invite_finish((q->>'id')::uuid,'accepted');
 assert public.wa_redeem('919000008003',(q->>'code')::uuid)='linked';
 assert public.wa_redeem('919000008003',(q->>'code')::uuid)='invalid';
end$$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','080f0000-0000-4000-8000-000000000003',true);
do $$declare r uuid;begin
 assert public.v2_is_operator();
 assert (public.v2_operator_overview()->>'open_reports')::int=1;
 r:=(public.v2_operator_overview()->'reports'->0->>'id')::uuid;
 perform public.v2_operator_decide(r,true,'Photo mismatch confirmed');
 assert (public.v2_operator_overview()->>'held')::int=1;
end$$;
select set_config('request.jwt.claim.sub','080f0000-0000-4000-8000-000000000001',true);
do $$begin
 begin perform public.v2_set_listing(current_setting('test.lot')::uuid,3000,true);raise exception 'UNEXPECTED_SUCCESS';exception when others then if sqlerrm='UNEXPECTED_SUCCESS' then raise;end if;end;
 assert (select count(*) from public.v2_catalogue())=0;
end$$;
select set_config('request.jwt.claim.sub','080f0000-0000-4000-8000-000000000003',true);
select public.v2_operator_release(current_setting('test.lot')::uuid,'Photo issue corrected');
select set_config('request.jwt.claim.sub','080f0000-0000-4000-8000-000000000001',true);
select public.v2_set_listing(current_setting('test.lot')::uuid,3000,true);
reset role;
do $$begin
 assert (select count(*) from private.v2_operator_audit)=2;
 assert not exists(select 1 from private.v2_wa_invites where code is not null);
end$$;
rollback;
\echo PASS 08H-I: consent, single send claim, bound redemption, role isolation, report dedup and audited moderation
