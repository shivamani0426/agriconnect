-- Only web uploads enrolled before upload are eligible for this cleanup.
create table private.v2_web_photo_drafts (
 path text primary key,
 expires_at timestamptz not null default clock_timestamp()+interval '1 day',
 cleared_at timestamptz
);
create index v2_web_photo_drafts_expiry on private.v2_web_photo_drafts(expires_at)
 where cleared_at is null;
alter table private.v2_web_photo_drafts enable row level security;
revoke all on private.v2_web_photo_drafts from public,anon,authenticated,service_role;

create function private.v2_begin_web_photo(p_request uuid,p_extension text)
returns text language plpgsql security definer set search_path='' as $$
declare
 sid uuid;
 upload_path text;
 attached_path text;
 expires timestamptz;
begin
 if auth.uid() is null or private.account_role() is distinct from 'farmer' then
  raise exception 'Farmer account required';
 end if;
 if p_request is null or p_extension is null or p_extension not in ('jpg','png','webp') then
  raise exception 'Invalid photo upload';
 end if;
 select id into sid from private.v2_sellers where owner_id=auth.uid() for update;
 if not found then raise exception 'Register public seller name first'; end if;
 upload_path:=sid::text||'/'||p_request::text||'.'||p_extension;

 -- After a lost publish response, keep the original request idempotent.
 select photo_path into attached_path from private.v2_lots where seller_id=sid and request_id=p_request;
 if found then
  if attached_path is distinct from upload_path then raise exception 'Publication request already used'; end if;
  return upload_path;
 end if;

 select d.expires_at into expires from private.v2_web_photo_drafts d where d.path=upload_path;
 if found then
  if expires<=clock_timestamp() then raise exception 'Photo upload expired' using errcode='PZ001'; end if;
  return upload_path;
 end if;
 if exists(select from storage.objects where bucket_id='v2-produce-photos' and name=upload_path)
    or exists(select from private.v2_wa_publish_photos where path=upload_path) then
  raise exception 'Photo path already used';
 end if;
 insert into private.v2_web_photo_drafts(path) values(upload_path);
 return upload_path;
end $$;

create function public.v2_begin_web_photo(p_request uuid,p_extension text)
returns text language sql security invoker set search_path='' as $$
 select private.v2_begin_web_photo(p_request,p_extension)
$$;

create function private.v2_web_photo_upload_open(p_path text) returns boolean
language plpgsql security definer set search_path='' as $$
declare expires timestamptz;
begin
 if not private.v2_owns_photo_namespace(p_path) then return false; end if;
 select expires_at into expires from private.v2_web_photo_drafts where path=p_path for share;
 return not found or expires>clock_timestamp();
end $$;

revoke all on function private.v2_begin_web_photo(uuid,text),public.v2_begin_web_photo(uuid,text),
 private.v2_web_photo_upload_open(text) from public,anon,authenticated,service_role;
grant execute on function private.v2_begin_web_photo(uuid,text),public.v2_begin_web_photo(uuid,text),
 private.v2_web_photo_upload_open(text) to authenticated;

alter policy v2_photo_upload on storage.objects with check(
 bucket_id='v2-produce-photos'
 and name~'^[0-9a-f-]{36}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|png|webp)$'
 and private.v2_web_photo_upload_open(name));

create function private.v2_attach_web_photo() returns trigger
language plpgsql set search_path='' as $$
declare expires timestamptz;
begin
 select expires_at into expires from private.v2_web_photo_drafts where path=new.photo_path for update;
 if found then
  if expires<=clock_timestamp() then raise exception 'Photo upload expired' using errcode='PZ001'; end if;
  delete from private.v2_web_photo_drafts where path=new.photo_path;
 end if;
 return new;
end $$;
revoke all on function private.v2_attach_web_photo() from public,anon,authenticated,service_role;
create trigger v2_attach_web_photo before insert on private.v2_lots
 for each row when (new.photo_path is not null) execute function private.v2_attach_web_photo();

-- Use the existing worker's 20-object Storage API batch. Skip web drafts locked by a publication or upload.
create or replace function private.v2_wa_expired_publish_photos()
returns text[] language sql volatile security definer set search_path='' as $$
 with whatsapp as materialized (
  select j.path from private.v2_wa_publish_photos j
  where j.expires_at<=clock_timestamp()
    and not exists(select from private.v2_lots l where l.photo_path=j.path)
  order by j.expires_at,j.path limit 20
 ), web as materialized (
  select d.path from private.v2_web_photo_drafts d
  where d.cleared_at is null and d.expires_at<=now()-interval '10 minutes'
    and not exists(select from private.v2_lots l where l.photo_path=d.path)
  order by d.expires_at,d.path limit (20-(select count(*) from whatsapp))
  for update of d skip locked
 )
 select array(select path from whatsapp union all select path from web)
$$;

create or replace function private.v2_wa_forget_publish_photo(p_path text)
returns void language sql security definer set search_path='' as $$
 delete from private.v2_wa_publish_photos j where j.path=p_path and j.expires_at<=clock_timestamp()
  and not exists(select from storage.objects o where o.bucket_id='v2-produce-photos' and o.name=j.path);
 -- Remember cleared paths so stale browser retries cannot upload the same key again.
 update private.v2_web_photo_drafts d set cleared_at=clock_timestamp()
 where d.path=p_path and d.cleared_at is null and d.expires_at<=now()-interval '10 minutes'
  and not exists(select from storage.objects o where o.bucket_id='v2-produce-photos' and o.name=d.path)
$$;

notify pgrst, 'reload schema';
