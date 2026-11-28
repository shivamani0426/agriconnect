-- AgriConnect 2.0 / 08A candidate schema. Apply only in a disposable database
-- until the full 2.0 cutover is approved. Does not change legacy FPO workflows.
begin;
create table private.v2_sellers (
 id uuid primary key default gen_random_uuid(),
 owner_id uuid not null unique references public.profiles(id),
 display_name text not null check(length(btrim(display_name)) between 1 and 100),
 created_at timestamptz not null default now()
);
create table private.v2_lots (
 id uuid primary key default gen_random_uuid(),
 seller_id uuid not null references private.v2_sellers(id),
 request_id uuid not null,
 original_price_paise_per_kg integer not null check(original_price_paise_per_kg>0),
 unique(seller_id,request_id),
 crop text not null check(length(btrim(crop)) between 1 and 100),
 grade text not null check(grade in ('A','B','C')),
 harvest_date date not null,
 price_paise_per_kg integer not null check(price_paise_per_kg>0),
 total_kg numeric(12,3) not null check(total_kg>0),
 available_kg numeric(12,3) not null check(available_kg>=0),
 reserved_kg numeric(12,3) not null default 0 check(reserved_kg>=0),
 delivered_kg numeric(12,3) not null default 0 check(delivered_kg>=0),
 photo_path text unique,
 published boolean not null default true,
 created_at timestamptz not null default now(),
 check(total_kg=available_kg+reserved_kg+delivered_kg)
);
create index v2_lots_seller_idx on private.v2_lots(seller_id);
create index v2_lots_catalogue_idx on private.v2_lots(crop,id) where published and available_kg>0;
alter table private.v2_sellers enable row level security;
alter table private.v2_lots enable row level security;
revoke all on private.v2_sellers,private.v2_lots from public,anon,authenticated;

-- Role comes from permanent server-controlled profile, not user-supplied JWT metadata.
create function private.v2_register_seller(p_name text) returns uuid
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); sid uuid;
begin
 if u is null or private.account_role() is distinct from 'farmer' then raise exception 'Farmer account required';end if;
 if p_name is null or length(btrim(p_name)) not between 1 and 100 then raise exception 'Public seller name required';end if;
 insert into private.v2_sellers(owner_id,display_name) values(u,btrim(p_name))
 on conflict(owner_id) do update set display_name=excluded.display_name returning id into sid;
 return sid;
end $$;
create function private.v2_publish_lot(p_crop text,p_grade text,p_date date,p_price integer,p_quantity numeric,p_request uuid,p_photo text default null) returns uuid
language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();sid uuid;lid uuid;prior private.v2_lots%rowtype;
begin
 if u is null or private.account_role() is distinct from 'farmer' then raise exception 'Farmer account required';end if;
 select id into sid from private.v2_sellers where owner_id=u for update;
 if sid is null then raise exception 'Register public seller name first';end if;
 if p_request is null or p_crop is null or length(btrim(p_crop)) not between 1 and 100 or p_grade is null or p_grade not in ('A','B','C') or p_date is null or p_date>current_date or p_price is null or p_price<=0 or p_quantity is null or p_quantity::text in ('NaN','Infinity','-Infinity') or p_quantity<0.001 or p_quantity>10000 or p_quantity<>round(p_quantity,3) then raise exception 'Invalid produce details';end if;
 select * into prior from private.v2_lots where seller_id=sid and request_id=p_request;
 if found then
  if prior.crop<>btrim(p_crop) or prior.grade<>p_grade or prior.harvest_date<>p_date or prior.original_price_paise_per_kg<>p_price or prior.total_kg<>p_quantity or prior.photo_path is distinct from p_photo then raise exception 'Publication request conflicts with existing listing';end if;
  return prior.id;
 end if;
 if p_photo is not null and (p_photo !~ ('^'||sid::text||'/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|png|webp)$') or not exists(select 1 from storage.objects where bucket_id='v2-produce-photos' and name=p_photo)) then raise exception 'Photo unavailable';end if;
 insert into private.v2_lots(seller_id,request_id,original_price_paise_per_kg,crop,grade,harvest_date,price_paise_per_kg,total_kg,available_kg,photo_path)
 values(sid,p_request,p_price,btrim(p_crop),p_grade,p_date,p_price,p_quantity,p_quantity,p_photo) returning id into lid;
 return lid;
end $$;
create function private.v2_set_listing(p_id uuid,p_price integer,p_published boolean) returns void
language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or private.account_role() is distinct from 'farmer' then raise exception 'Farmer account required';end if;
 if p_price is null or p_price<=0 or p_published is null then raise exception 'Invalid listing settings';end if;
 update private.v2_lots l set price_paise_per_kg=p_price,published=p_published
 where l.id=p_id and exists(select 1 from private.v2_sellers s where s.id=l.seller_id and s.owner_id=auth.uid());
 if not found then raise exception 'Listing unavailable';end if;
end $$;
create function private.v2_my_inventory() returns table(lot_id uuid,crop text,grade text,harvest_date date,price_paise_per_kg integer,total_kg numeric,available_kg numeric,reserved_kg numeric,delivered_kg numeric,published boolean,photo_path text)
language sql stable security definer set search_path='' as $$
 select l.id,l.crop,l.grade,l.harvest_date,l.price_paise_per_kg,l.total_kg,l.available_kg,l.reserved_kg,l.delivered_kg,l.published,l.photo_path
 from private.v2_lots l join private.v2_sellers s on s.id=l.seller_id
 where s.owner_id=auth.uid() and private.account_role()='farmer' order by l.created_at desc,l.id
$$;
-- Shared catalogue is a projection, not a common writable stock balance.
-- Seller id is a distinct public identifier, not an auth user UUID.
create function private.v2_catalogue(p_after uuid default null,p_limit integer default 50)
returns table(lot_id uuid,seller_id uuid,seller_name text,crop text,declared_grade text,harvest_date date,price_paise_per_kg integer,available_kg numeric,has_photo boolean)
language sql stable security definer set search_path='' as $$
 select l.id,s.id,s.display_name,l.crop,l.grade,l.harvest_date,l.price_paise_per_kg,l.available_kg,l.photo_path is not null
 from private.v2_lots l join private.v2_sellers s on s.id=l.seller_id
 where auth.uid() is not null and private.account_role() in ('farmer','customer')
 and l.published and l.available_kg>0 and (p_after is null or l.id>p_after)
 order by l.id limit least(100,greatest(1,coalesce(p_limit,50)))
$$;
-- Resolve one exact public listing to a photo without exposing auth UUIDs in the catalogue.
create function private.v2_photo_path(p_id uuid) returns text language sql stable security definer set search_path='' as $$
 select l.photo_path from private.v2_lots l join private.v2_sellers s on s.id=l.seller_id
 where l.id=p_id and auth.uid() is not null and
 ((private.account_role()='farmer' and s.owner_id=auth.uid()) or
 (private.account_role() in ('farmer','customer') and l.published and l.available_kg>0))
$$;
create function private.v2_owns_photo_namespace(p_name text) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and private.account_role()='farmer' and exists(
 select 1 from private.v2_sellers s where s.owner_id=auth.uid() and split_part(p_name,'/',1)=s.id::text)
$$;
create function private.v2_can_read_photo(p_name text) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and private.account_role() in ('farmer','customer') and exists(
 select 1 from private.v2_lots l where l.photo_path=p_name and l.published and l.available_kg>0)
$$;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
 values('v2-produce-photos','v2-produce-photos',false,5242880,array['image/jpeg','image/png','image/webp']);
create policy v2_photo_upload on storage.objects for insert to authenticated with check(
 bucket_id='v2-produce-photos' and private.v2_owns_photo_namespace(name)
 and name~('^[0-9a-f-]{36}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|png|webp)$'));
create policy v2_photo_read on storage.objects for select to authenticated using(
 bucket_id='v2-produce-photos' and (private.v2_owns_photo_namespace(name) or private.v2_can_read_photo(name)));
-- Invoker wrappers keep SECURITY DEFINER routines outside exposed public schema.
create function public.v2_register_seller(p_name text) returns uuid language sql security invoker set search_path='' as $$ select private.v2_register_seller(p_name) $$;
create function public.v2_publish_lot(p_crop text,p_grade text,p_date date,p_price integer,p_quantity numeric,p_request uuid,p_photo text default null) returns uuid language sql security invoker set search_path='' as $$ select private.v2_publish_lot(p_crop,p_grade,p_date,p_price,p_quantity,p_request,p_photo) $$;
create function public.v2_set_listing(p_id uuid,p_price integer,p_published boolean) returns void language sql security invoker set search_path='' as $$ select private.v2_set_listing(p_id,p_price,p_published) $$;
create function public.v2_my_inventory() returns table(lot_id uuid,crop text,grade text,harvest_date date,price_paise_per_kg integer,total_kg numeric,available_kg numeric,reserved_kg numeric,delivered_kg numeric,published boolean,photo_path text) language sql stable security invoker set search_path='' as $$ select * from private.v2_my_inventory() $$;
create function public.v2_catalogue(p_after uuid default null,p_limit integer default 50) returns table(lot_id uuid,seller_id uuid,seller_name text,crop text,declared_grade text,harvest_date date,price_paise_per_kg integer,available_kg numeric,has_photo boolean) language sql stable security invoker set search_path='' as $$ select * from private.v2_catalogue(p_after,p_limit) $$;
create function public.v2_photo_path(p_id uuid) returns text language sql stable security invoker set search_path='' as $$ select private.v2_photo_path(p_id) $$;
revoke all on function private.v2_register_seller(text),private.v2_publish_lot(text,text,date,integer,numeric,uuid,text),private.v2_set_listing(uuid,integer,boolean),private.v2_my_inventory(),private.v2_catalogue(uuid,integer),private.v2_photo_path(uuid),private.v2_can_read_photo(text),private.v2_owns_photo_namespace(text),public.v2_register_seller(text),public.v2_publish_lot(text,text,date,integer,numeric,uuid,text),public.v2_set_listing(uuid,integer,boolean),public.v2_my_inventory(),public.v2_catalogue(uuid,integer),public.v2_photo_path(uuid) from public,anon,authenticated;
grant execute on function private.v2_register_seller(text),private.v2_publish_lot(text,text,date,integer,numeric,uuid,text),private.v2_set_listing(uuid,integer,boolean),private.v2_my_inventory(),private.v2_catalogue(uuid,integer),private.v2_photo_path(uuid),private.v2_can_read_photo(text),private.v2_owns_photo_namespace(text),public.v2_register_seller(text),public.v2_publish_lot(text,text,date,integer,numeric,uuid,text),public.v2_set_listing(uuid,integer,boolean),public.v2_my_inventory(),public.v2_catalogue(uuid,integer),public.v2_photo_path(uuid) to authenticated;
create function private.v2_my_seller() returns table(id uuid,display_name text)
language sql stable security definer set search_path='' as $$
 select s.id,s.display_name from private.v2_sellers s
 where s.owner_id=auth.uid() and private.account_role()='farmer'
$$;
create function public.v2_my_seller() returns table(id uuid,display_name text)
language sql stable security invoker set search_path='' as $$ select * from private.v2_my_seller() $$;
revoke all on function private.v2_my_seller(),public.v2_my_seller() from public,anon,authenticated;
grant execute on function private.v2_my_seller(),public.v2_my_seller() to authenticated;
commit;
