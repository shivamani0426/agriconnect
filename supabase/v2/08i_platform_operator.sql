begin;
-- Operators are explicitly provisioned by a database owner, never by profile role or browser metadata.
create table private.v2_operators(user_id uuid primary key references public.profiles(id),enabled boolean not null default true,created_at timestamptz not null default now());
create table private.v2_reports(id uuid primary key default gen_random_uuid(),reporter_id uuid not null references public.profiles(id),lot_id uuid not null references private.v2_lots(id),reason text not null check(reason in ('misleading','unsafe','wrong_photo','other')),status text not null default 'open' check(status in ('open','dismissed','resolved')),created_at timestamptz not null default now(),unique(reporter_id,lot_id));
create table private.v2_operator_audit(id bigint generated always as identity primary key,operator_id uuid not null references public.profiles(id),action text not null,subject_id uuid not null,reason text not null,created_at timestamptz not null default now());
alter table private.v2_lots add column moderation_hold boolean not null default false;
alter table private.v2_lots add constraint v2_held_not_published check(not moderation_hold or not published);
alter table private.v2_operators enable row level security;
revoke all on private.v2_operators from public,anon,authenticated,service_role;
alter table private.v2_reports enable row level security;
revoke all on private.v2_reports from public,anon,authenticated,service_role;
alter table private.v2_operator_audit enable row level security;
revoke all on private.v2_operator_audit from public,anon,authenticated,service_role;
create function private.v2_is_operator() returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from private.v2_operators where user_id=auth.uid() and enabled)$$;
create function private.v2_report_listing(p_lot uuid,p_reason text) returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or private.account_role() is distinct from 'customer' or p_reason is null or p_reason not in ('misleading','unsafe','wrong_photo','other') then raise exception 'Valid customer report required';end if;
 if not exists(select 1 from private.v2_lots where id=p_lot and published) then raise exception 'Listing unavailable';end if;
 perform 1 from public.profiles where id=auth.uid() for update;
 if (select count(*) from private.v2_reports where reporter_id=auth.uid() and created_at>now()-interval '1 day')>=10 then raise exception 'Daily report limit reached';end if;
 insert into private.v2_reports(reporter_id,lot_id,reason) values(auth.uid(),p_lot,p_reason) on conflict(reporter_id,lot_id) do nothing;
end $$;
create function private.v2_operator_overview() returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if not private.v2_is_operator() then raise exception 'Operator access required';end if;
 return jsonb_build_object('farmers',(select count(*) from private.v2_sellers),'published',(select count(*) from private.v2_lots where published),'held',(select count(*) from private.v2_lots where moderation_hold),'orders',(select count(*) from private.v2_orders),'delivered',(select count(*) from private.v2_orders where status='delivered'),'simulated_farmer_paise',(select coalesce(sum(farmer_paise),0) from private.v2_orders where status='delivered'),'simulated_platform_paise',(select coalesce(sum(platform_paise),0) from private.v2_orders where status='delivered'),'open_reports',(select count(*) from private.v2_reports where status='open'),'reports',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select r.id,r.lot_id,r.reason,r.created_at,l.crop,s.display_name,l.moderation_hold from private.v2_reports r join private.v2_lots l on l.id=r.lot_id join private.v2_sellers s on s.id=l.seller_id where r.status='open' order by r.created_at desc,r.id limit 50) x),'[]'::jsonb),'held_listings',coalesce((select jsonb_agg(to_jsonb(x)) from (select l.id,l.crop,s.display_name from private.v2_lots l join private.v2_sellers s on s.id=l.seller_id where l.moderation_hold order by l.created_at desc limit 50) x),'[]'::jsonb));
end $$;
create function private.v2_operator_decide(p_report uuid,p_hold boolean,p_reason text) returns void language plpgsql security definer set search_path='' as $$
declare r private.v2_reports%rowtype;
begin
 if not private.v2_is_operator() then raise exception 'Operator access required';end if;
 if p_hold is null or p_reason is null or length(btrim(p_reason)) not between 5 and 300 then raise exception 'Decision reason required';end if;
 select * into r from private.v2_reports where id=p_report and status='open' for update;
 if not found then raise exception 'Report unavailable';end if;
 if p_hold then update private.v2_lots set moderation_hold=true,published=false where id=r.lot_id;end if;
 update private.v2_reports set status=case when p_hold then 'resolved' else 'dismissed' end where id=p_report;
 insert into private.v2_operator_audit(operator_id,action,subject_id,reason) values(auth.uid(),case when p_hold then 'hold_listing' else 'dismiss_report' end,r.lot_id,btrim(p_reason));
end $$;
create function private.v2_operator_release(p_lot uuid,p_reason text) returns void language plpgsql security definer set search_path='' as $$
begin
 if not private.v2_is_operator() then raise exception 'Operator access required';end if;
 if p_reason is null or length(btrim(p_reason)) not between 5 and 300 then raise exception 'Decision reason required';end if;
 update private.v2_lots set moderation_hold=false where id=p_lot and moderation_hold;
 if not found then raise exception 'Held listing unavailable';end if;
 insert into private.v2_operator_audit(operator_id,action,subject_id,reason) values(auth.uid(),'release_hold',p_lot,btrim(p_reason));
end $$;
create function public.v2_is_operator() returns boolean language sql security invoker set search_path='' as $$select private.v2_is_operator()$$;
revoke all on function public.v2_is_operator(),private.v2_is_operator() from public,anon,authenticated,service_role;
grant execute on function public.v2_is_operator(),private.v2_is_operator() to authenticated;
create function public.v2_report_listing(p_lot uuid,p_reason text) returns void language sql security invoker set search_path='' as $$select private.v2_report_listing(p_lot,p_reason)$$;
revoke all on function public.v2_report_listing(uuid,text),private.v2_report_listing(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.v2_report_listing(uuid,text),private.v2_report_listing(uuid,text) to authenticated;
create function public.v2_operator_overview() returns jsonb language sql security invoker set search_path='' as $$select private.v2_operator_overview()$$;
revoke all on function public.v2_operator_overview(),private.v2_operator_overview() from public,anon,authenticated,service_role;
grant execute on function public.v2_operator_overview(),private.v2_operator_overview() to authenticated;
create function public.v2_operator_decide(p_report uuid,p_hold boolean,p_reason text) returns void language sql security invoker set search_path='' as $$select private.v2_operator_decide(p_report,p_hold,p_reason)$$;
revoke all on function public.v2_operator_decide(uuid,boolean,text),private.v2_operator_decide(uuid,boolean,text) from public,anon,authenticated,service_role;
grant execute on function public.v2_operator_decide(uuid,boolean,text),private.v2_operator_decide(uuid,boolean,text) to authenticated;
create function public.v2_operator_release(p_lot uuid,p_reason text) returns void language sql security invoker set search_path='' as $$select private.v2_operator_release(p_lot,p_reason)$$;
revoke all on function public.v2_operator_release(uuid,text),private.v2_operator_release(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.v2_operator_release(uuid,text),private.v2_operator_release(uuid,text) to authenticated;
commit;
