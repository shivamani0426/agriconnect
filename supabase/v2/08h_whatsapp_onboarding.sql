begin;
-- Proactive onboarding is opt-in; only the server can claim a send. No direct client access.
create table private.v2_wa_invites(
 id uuid primary key default gen_random_uuid(),user_id uuid not null references public.profiles(id),
 phone_hash text not null,code uuid,created_at timestamptz not null default clock_timestamp(),
 expires_at timestamptz not null,state text not null default 'queued' check(state in ('queued','sending','accepted','unknown','rejected','expired')),
 taken_at timestamptz
);
create index v2_wa_invite_phone on private.v2_wa_invites(phone_hash,created_at);
create index v2_wa_invite_user on private.v2_wa_invites(user_id,created_at);
alter table private.v2_wa_invites enable row level security;
revoke all on private.v2_wa_invites from public,anon,authenticated,service_role;
create function private.v2_wa_invite(p_phone text,p_consent boolean) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();h text;t jsonb;
begin
 if u is null or not coalesce(private.account_role() in ('farmer','customer'),false) or p_consent is distinct from true or p_phone is null or p_phone!~'^[1-9][0-9]{6,14}$' then raise exception 'Consent and valid account required';end if;
 h:=encode(sha256(convert_to(p_phone,'UTF8')),'hex');
 perform pg_advisory_xact_lock(hashtextextended('v2_invite:'||p_phone,0));
 perform 1 from public.profiles where id=u for update;
 if exists(select 1 from private.wa_links where phone=p_phone) then raise exception 'Number already linked';end if;
 if exists(select 1 from private.v2_wa_invites where (phone_hash=h or user_id=u) and created_at>clock_timestamp()-interval '10 minutes') then raise exception 'Please wait ten minutes before another invitation';end if;
 if (select count(*) from private.v2_wa_invites where phone_hash=h and created_at>clock_timestamp()-interval '1 day')>=3 or (select count(*) from private.v2_wa_invites where user_id=u and created_at>clock_timestamp()-interval '1 day')>=3 then raise exception 'Daily invitation limit reached';end if;
 t:=private.wa_begin(p_phone);
 insert into private.v2_wa_invites(user_id,phone_hash,code,expires_at) values(u,h,(t->>'code')::uuid,(t->>'expires_at')::timestamptz);
 return jsonb_build_object('expires_at',t->'expires_at','state','queued');
end $$;
create function private.v2_wa_invite_take(p_phone text) returns jsonb language plpgsql security definer set search_path='' as $$
declare h text;q private.v2_wa_invites%rowtype;
begin
 if p_phone is null or p_phone!~'^[1-9][0-9]{6,14}$' then return null;end if;
 h:=encode(sha256(convert_to(p_phone,'UTF8')),'hex');
 perform pg_advisory_xact_lock(hashtextextended('v2_invite:'||p_phone,0));
 select i.* into q from private.v2_wa_invites i join private.wa_link_requests r on r.user_id=i.user_id and r.phone=p_phone and r.code_hash=sha256(convert_to(i.code::text,'UTF8')) join public.profiles p on p.id=i.user_id
 where i.phone_hash=h and i.state='queued' and i.expires_at>clock_timestamp() and r.expires_at>clock_timestamp() and p.account_role in ('farmer','customer') and not exists(select 1 from private.wa_links where phone=p_phone or user_id=i.user_id)
 order by i.created_at limit 1 for update of i skip locked;
 if not found then return null;end if;
 update private.v2_wa_invites set state='sending',taken_at=clock_timestamp(),code=null where id=q.id;
 return jsonb_build_object('id',q.id,'code',q.code);
end $$;
create function private.v2_wa_invite_finish(p_id uuid,p_state text) returns void language plpgsql security definer set search_path='' as $$
begin
 if p_state is null or p_state not in ('accepted','unknown','rejected') then raise exception 'Invalid send result';end if;
 update private.v2_wa_invites set state=p_state,code=null where id=p_id and state='sending';
end $$;
create function private.v2_wa_invite_cleanup() returns void language plpgsql security definer set search_path='' as $$
begin
 update private.v2_wa_invites i set state='expired',code=null where state='queued' and (expires_at<=clock_timestamp() or not exists(select 1 from private.wa_link_requests r where r.user_id=i.user_id and r.code_hash=sha256(convert_to(i.code::text,'UTF8'))));
 update private.v2_wa_invites set state='unknown',code=null where state='sending' and taken_at<clock_timestamp()-interval '1 minute';
 delete from private.v2_wa_invites where created_at<clock_timestamp()-interval '7 days';
end $$;
create function private.v2_wa_invite_status() returns text language sql stable security definer set search_path='' as $$
 select i.state from private.v2_wa_invites i join private.wa_link_requests r on r.user_id=i.user_id where i.user_id=auth.uid() and r.expires_at>now() and i.expires_at=r.expires_at order by i.created_at desc limit 1
$$;
create function public.v2_wa_invite(p_phone text,p_consent boolean) returns jsonb language sql security invoker set search_path='' as $$select private.v2_wa_invite(p_phone,p_consent)$$;
revoke all on function public.v2_wa_invite(text,boolean),private.v2_wa_invite(text,boolean) from public,anon,authenticated,service_role;
grant execute on function public.v2_wa_invite(text,boolean),private.v2_wa_invite(text,boolean) to authenticated;
create function public.v2_wa_invite_take(p_phone text) returns jsonb language sql security invoker set search_path='' as $$select private.v2_wa_invite_take(p_phone)$$;
revoke all on function public.v2_wa_invite_take(text),private.v2_wa_invite_take(text) from public,anon,authenticated,service_role;
grant execute on function public.v2_wa_invite_take(text),private.v2_wa_invite_take(text) to service_role;
create function public.v2_wa_invite_finish(p_id uuid,p_state text) returns void language sql security invoker set search_path='' as $$select private.v2_wa_invite_finish(p_id,p_state)$$;
revoke all on function public.v2_wa_invite_finish(uuid,text),private.v2_wa_invite_finish(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.v2_wa_invite_finish(uuid,text),private.v2_wa_invite_finish(uuid,text) to service_role;
create function public.v2_wa_invite_cleanup() returns void language sql security invoker set search_path='' as $$select private.v2_wa_invite_cleanup()$$;
revoke all on function public.v2_wa_invite_cleanup(),private.v2_wa_invite_cleanup() from public,anon,authenticated,service_role;
grant execute on function public.v2_wa_invite_cleanup(),private.v2_wa_invite_cleanup() to service_role;
create function public.v2_wa_invite_status() returns text language sql security invoker set search_path='' as $$select private.v2_wa_invite_status()$$;
revoke all on function public.v2_wa_invite_status(),private.v2_wa_invite_status() from public,anon,authenticated,service_role;
grant execute on function public.v2_wa_invite_status(),private.v2_wa_invite_status() to authenticated;
commit;
