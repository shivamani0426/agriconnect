-- Prepare 2.0 without enabling direct trading. No legacy changes.
-- AgriConnect 2.0 / 08A candidate schema. Apply only in a disposable database
-- until the full 2.0 cutover is approved. Does not change legacy FPO workflows.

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

create function private.v2_my_seller() returns table(id uuid,display_name text)
language sql stable security definer set search_path='' as $$
 select s.id,s.display_name from private.v2_sellers s
 where s.owner_id=auth.uid() and private.account_role()='farmer'
$$;
create function public.v2_my_seller() returns table(id uuid,display_name text)
language sql stable security invoker set search_path='' as $$ select * from private.v2_my_seller() $$;
revoke all on function private.v2_my_seller(),public.v2_my_seller() from public,anon,authenticated;


create table private.v2_carts(customer_id uuid primary key references public.profiles(id),revision bigint not null default 0);
create table private.v2_cart_lines(customer_id uuid not null references private.v2_carts(customer_id),lot_id uuid not null references private.v2_lots(id),quantity_kg numeric(12,3) not null check(quantity_kg>0),quoted_price integer not null check(quoted_price>0),primary key(customer_id,lot_id));
create table private.v2_checkouts(id uuid primary key default gen_random_uuid(),customer_id uuid not null references public.profiles(id),request_id uuid not null,cart_revision bigint not null,address text not null,created_at timestamptz not null default now(),unique(customer_id,request_id));
create table private.v2_orders(id uuid primary key default gen_random_uuid(),checkout_id uuid not null references private.v2_checkouts(id),seller_id uuid not null references private.v2_sellers(id),status text not null default 'pending' check(status in ('pending','accepted','packed','dispatched','arrived','delivered','cancelled')),gross_paise bigint not null default 0 check(gross_paise>=0),platform_paise bigint not null default 0 check(platform_paise>=0),farmer_paise bigint not null default 0 check(farmer_paise>=0),payment_status text not null default 'simulated_paid' check(payment_status in ('simulated_paid','simulated_refunded')),updated_at timestamptz not null default now(),unique(checkout_id,seller_id),check(gross_paise=platform_paise+farmer_paise));
create table private.v2_order_lines(id uuid primary key default gen_random_uuid(),order_id uuid not null references private.v2_orders(id),lot_id uuid not null references private.v2_lots(id),crop text not null,grade text not null,seller_name text not null,quantity_kg numeric(12,3) not null check(quantity_kg>0),price_paise integer not null check(price_paise>0),gross_paise bigint not null check(gross_paise>0),unique(order_id,lot_id));
create table private.v2_order_events(id bigint generated always as identity primary key,order_id uuid not null references private.v2_orders(id),status text not null,created_at timestamptz not null default now());
create table private.v2_reviews(line_id uuid primary key references private.v2_order_lines(id),stars smallint not null check(stars between 1 and 5),created_at timestamptz not null default now());
create index v2_orders_seller on private.v2_orders(seller_id,status);
create index v2_checkouts_customer on private.v2_checkouts(customer_id,created_at);
alter table private.v2_carts enable row level security;
revoke all on private.v2_carts from public,anon,authenticated;
alter table private.v2_cart_lines enable row level security;
revoke all on private.v2_cart_lines from public,anon,authenticated;
alter table private.v2_checkouts enable row level security;
revoke all on private.v2_checkouts from public,anon,authenticated;
alter table private.v2_orders enable row level security;
revoke all on private.v2_orders from public,anon,authenticated;
alter table private.v2_order_lines enable row level security;
revoke all on private.v2_order_lines from public,anon,authenticated;
alter table private.v2_order_events enable row level security;
revoke all on private.v2_order_events from public,anon,authenticated;
alter table private.v2_reviews enable row level security;
revoke all on private.v2_reviews from public,anon,authenticated;
create function private.v2_cart() returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); rev bigint;
begin
 if u is null or private.account_role() is distinct from 'customer' then raise exception 'Customer account required';end if;
 return jsonb_build_object('revision',coalesce((select revision from private.v2_carts where customer_id=u),0),'lines',coalesce((select jsonb_agg(jsonb_build_object('lot_id',l.id,'crop',l.crop,'seller_name',s.display_name,'quantity_kg',c.quantity_kg,'quoted_price',c.quoted_price,'current_price',l.price_paise_per_kg,'available_kg',l.available_kg,'published',l.published) order by l.id) from private.v2_cart_lines c join private.v2_lots l on l.id=c.lot_id join private.v2_sellers s on s.id=l.seller_id where c.customer_id=u),'[]'::jsonb));
end;
$$;
create function public.v2_cart() returns jsonb language sql security invoker set search_path='' as $$ select private.v2_cart() $$;
revoke all on function private.v2_cart(),public.v2_cart() from public,anon,authenticated;

create function private.v2_cart_set(p_lot uuid,p_qty numeric,p_price integer,p_revision bigint) returns void language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();rev bigint;l private.v2_lots%rowtype;
begin
 if u is null or private.account_role() is distinct from 'customer' then raise exception 'Customer account required';end if;
 if p_lot is null or p_qty is null or p_qty::text in ('NaN','Infinity','-Infinity') or p_qty<0 or p_qty>10000 or p_qty<>round(p_qty,3) then raise exception 'Invalid quantity';end if;
 insert into private.v2_carts(customer_id) values(u) on conflict do nothing;
 select revision into rev from private.v2_carts where customer_id=u for update;
 if rev is distinct from p_revision then raise exception 'Cart changed; refresh';end if;
 if p_qty=0 then delete from private.v2_cart_lines where customer_id=u and lot_id=p_lot;
 else
  select * into l from private.v2_lots where id=p_lot;
  if not found or not l.published or l.available_kg<p_qty or l.price_paise_per_kg is distinct from p_price or round(p_qty*p_price)<1 then raise exception 'Stock or price changed; refresh';end if;
  if not exists(select 1 from private.v2_cart_lines where customer_id=u and lot_id=p_lot) and (select count(*) from private.v2_cart_lines where customer_id=u)>=20 then raise exception 'Maximum 20 cart lines';end if;
  insert into private.v2_cart_lines values(u,p_lot,p_qty,p_price) on conflict(customer_id,lot_id) do update set quantity_kg=excluded.quantity_kg,quoted_price=excluded.quoted_price;
 end if;
 update private.v2_carts set revision=revision+1 where customer_id=u;
end;
$$;
create function public.v2_cart_set(p_lot uuid,p_qty numeric,p_price integer,p_revision bigint) returns void language sql security invoker set search_path='' as $$ select private.v2_cart_set(p_lot,p_qty,p_price,p_revision) $$;
revoke all on function private.v2_cart_set(uuid,numeric,integer,bigint),public.v2_cart_set(uuid,numeric,integer,bigint) from public,anon,authenticated;

create function private.v2_checkout(p_request uuid,p_revision bigint,p_address text) returns uuid language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid(); rev bigint; prior private.v2_checkouts%rowtype; cid uuid; oid uuid; r record; l private.v2_lots%rowtype; amount bigint; seller_name text;
begin
 if u is null or private.account_role() is distinct from 'customer' then raise exception 'Customer account required';end if;
 if p_request is null or p_revision is null or p_address is null or length(btrim(p_address)) not between 5 and 300 then raise exception 'Valid delivery address required';end if;
 insert into private.v2_carts(customer_id) values(u) on conflict do nothing;
 select revision into rev from private.v2_carts where customer_id=u for update;
 select * into prior from private.v2_checkouts where customer_id=u and request_id=p_request;
 if found then
  if prior.cart_revision<>p_revision or prior.address<>btrim(p_address) then raise exception 'Checkout request conflict';end if;
  return prior.id;
 end if;
 if rev<>p_revision then raise exception 'Cart changed; refresh';end if;
 if not exists(select 1 from private.v2_cart_lines where customer_id=u) then raise exception 'Cart is empty';end if;
 insert into private.v2_checkouts(customer_id,request_id,cart_revision,address) values(u,p_request,rev,btrim(p_address)) returning id into cid;
 for r in select * from private.v2_cart_lines where customer_id=u order by lot_id loop
  select * into l from private.v2_lots where id=r.lot_id for update;
  if not found or not l.published or l.available_kg<r.quantity_kg or l.price_paise_per_kg<>r.quoted_price then raise exception 'Stock or price changed; refresh';end if;
  amount:=round(r.quantity_kg*r.quoted_price)::bigint;
  if amount<1 then raise exception 'Invalid line total';end if;
  select display_name into seller_name from private.v2_sellers where id=l.seller_id;
  insert into private.v2_orders(checkout_id,seller_id) values(cid,l.seller_id) on conflict(checkout_id,seller_id) do nothing;
  select id into oid from private.v2_orders where checkout_id=cid and seller_id=l.seller_id;
  insert into private.v2_order_lines(order_id,lot_id,crop,grade,seller_name,quantity_kg,price_paise,gross_paise) values(oid,l.id,l.crop,l.grade,seller_name,r.quantity_kg,r.quoted_price,amount);
  update private.v2_orders set gross_paise=gross_paise+amount,farmer_paise=farmer_paise+amount where id=oid;
  update private.v2_lots set available_kg=available_kg-r.quantity_kg,reserved_kg=reserved_kg+r.quantity_kg where id=l.id;
 end loop;
 insert into private.v2_order_events(order_id,status) select id,'pending' from private.v2_orders where checkout_id=cid;
 delete from private.v2_cart_lines where customer_id=u;
 update private.v2_carts set revision=revision+1 where customer_id=u;
 return cid;
end;
$$;
create function public.v2_checkout(p_request uuid,p_revision bigint,p_address text) returns uuid language sql security invoker set search_path='' as $$ select private.v2_checkout(p_request,p_revision,p_address) $$;
revoke all on function private.v2_checkout(uuid,bigint,text),public.v2_checkout(uuid,bigint,text) from public,anon,authenticated;

create function private.v2_transition(p_order uuid,p_next text) returns void language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();o record;r record;buyer boolean;seller boolean;
begin
 if u is null then raise exception 'Sign in required';end if;
 select a.*,c.customer_id,s.owner_id into o from private.v2_orders a join private.v2_checkouts c on c.id=a.checkout_id join private.v2_sellers s on s.id=a.seller_id where a.id=p_order for update of a;
 if not found then raise exception 'Order unavailable';end if;
 buyer:=o.customer_id=u and private.account_role()='customer';seller:=o.owner_id=u and private.account_role()='farmer';
 if not coalesce(buyer or seller,false) then raise exception 'Order unavailable';end if;
 if o.status=p_next then return;end if;
 if not coalesce((buyer and ((p_next='cancelled' and o.status in ('pending','accepted')) or (p_next='delivered' and o.status='arrived'))) or (seller and ((o.status='pending' and p_next='accepted') or (o.status='accepted' and p_next='packed') or (o.status='packed' and p_next='dispatched') or (o.status='dispatched' and p_next='arrived') or (p_next='cancelled' and o.status in ('pending','accepted','packed')))),false) then raise exception 'Transition not permitted';end if;
 if p_next in ('cancelled','delivered') then
  for r in select * from private.v2_order_lines where order_id=p_order order by lot_id loop
   update private.v2_lots set reserved_kg=reserved_kg-r.quantity_kg,available_kg=available_kg+case when p_next='cancelled' then r.quantity_kg else 0 end,delivered_kg=delivered_kg+case when p_next='delivered' then r.quantity_kg else 0 end where id=r.lot_id and reserved_kg>=r.quantity_kg;
   if not found then raise exception 'Reservation mismatch';end if;
  end loop;
 end if;
 update private.v2_orders set status=p_next,updated_at=now(),payment_status=case when p_next='cancelled' then 'simulated_refunded' else payment_status end where id=p_order;
 insert into private.v2_order_events(order_id,status) values(p_order,p_next);
end;
$$;
create function public.v2_transition(p_order uuid,p_next text) returns void language sql security invoker set search_path='' as $$ select private.v2_transition(p_order,p_next) $$;
revoke all on function private.v2_transition(uuid,text),public.v2_transition(uuid,text) from public,anon,authenticated;

create function private.v2_orders(p_before timestamptz,p_limit integer) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if u is null or not coalesce(private.account_role() in ('farmer','customer'),false) then raise exception 'Sign in required';end if;
 return coalesce((select jsonb_agg(x.obj order by x.created_at desc,x.id) from (select c.created_at,o.id,jsonb_build_object('id',o.id,'status',o.status,'seller_name',s.display_name,'address',case when o.status not in ('cancelled','delivered') then c.address else null end,'gross_paise',o.gross_paise,'farmer_paise',o.farmer_paise,'platform_paise',o.platform_paise,'payment_status',o.payment_status,'created_at',c.created_at,'lines',(select jsonb_agg(jsonb_build_object('id',l.id,'crop',l.crop,'grade',l.grade,'quantity_kg',l.quantity_kg,'price_paise',l.price_paise,'gross_paise',l.gross_paise,'stars',r.stars) order by l.id) from private.v2_order_lines l left join private.v2_reviews r on r.line_id=l.id where l.order_id=o.id)) obj from private.v2_orders o join private.v2_checkouts c on c.id=o.checkout_id join private.v2_sellers s on s.id=o.seller_id where ((private.account_role()='customer' and c.customer_id=u) or (private.account_role()='farmer' and s.owner_id=u)) and (p_before is null or c.created_at<=p_before) order by c.created_at desc,o.id limit least(100,greatest(1,coalesce(p_limit,50)))) x),'[]'::jsonb);
end;
$$;
create function public.v2_orders(p_before timestamptz,p_limit integer) returns jsonb language sql security invoker set search_path='' as $$ select private.v2_orders(p_before,p_limit) $$;
revoke all on function private.v2_orders(timestamptz,integer),public.v2_orders(timestamptz,integer) from public,anon,authenticated;

create function private.v2_review(p_line uuid,p_stars integer) returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or private.account_role() is distinct from 'customer' or p_stars is null or p_stars not between 1 and 5 then raise exception 'Valid customer rating required';end if;
 if not exists(select 1 from private.v2_order_lines l join private.v2_orders o on o.id=l.order_id join private.v2_checkouts c on c.id=o.checkout_id where l.id=p_line and o.status='delivered' and c.customer_id=auth.uid()) then raise exception 'Review available only after confirming receipt';end if;
 insert into private.v2_reviews(line_id,stars) values(p_line,p_stars) on conflict(line_id) do nothing;
 if not exists(select 1 from private.v2_reviews where line_id=p_line and stars=p_stars) then raise exception 'Review already submitted';end if;
end;
$$;
create function public.v2_review(p_line uuid,p_stars integer) returns void language sql security invoker set search_path='' as $$ select private.v2_review(p_line,p_stars) $$;
revoke all on function private.v2_review(uuid,integer),public.v2_review(uuid,integer) from public,anon,authenticated;

create function private.v2_rankings() returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(private.account_role() in ('farmer','customer'),false) then raise exception 'Sign in required';end if;
 return jsonb_build_object('top_selling',coalesce((select jsonb_agg(to_jsonb(x) order by x.delivered_orders desc,x.seller_id) from (select s.id seller_id,s.display_name,count(*) delivered_orders from private.v2_orders o join private.v2_sellers s on s.id=o.seller_id where o.status='delivered' group by s.id,s.display_name order by count(*) desc,s.id limit 20) x),'[]'::jsonb),'top_rated',coalesce((select jsonb_agg(to_jsonb(y) order by y.rating desc,y.buyers desc,y.seller_id) from (select s.id seller_id,s.display_name,round(avg(r.stars),2) rating,count(distinct c.customer_id) buyers from private.v2_reviews r join private.v2_order_lines l on l.id=r.line_id join private.v2_orders o on o.id=l.order_id join private.v2_checkouts c on c.id=o.checkout_id join private.v2_sellers s on s.id=o.seller_id where o.status='delivered' group by s.id,s.display_name having count(distinct c.customer_id)>=3 order by rating desc,buyers desc,s.id limit 20) y),'[]'::jsonb));
end;
$$;
create function public.v2_rankings() returns jsonb language sql security invoker set search_path='' as $$ select private.v2_rankings() $$;
revoke all on function private.v2_rankings(),public.v2_rankings() from public,anon,authenticated;

create function private.v2_earnings() returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or private.account_role() is distinct from 'farmer' then raise exception 'Farmer account required';end if;
 return (select jsonb_build_object('delivered_paise',coalesce(sum(o.farmer_paise) filter(where o.status='delivered'),0),'pending_paise',coalesce(sum(o.farmer_paise) filter(where o.status not in ('delivered','cancelled')),0),'cancelled_paise',coalesce(sum(o.gross_paise) filter(where o.status='cancelled'),0)) from private.v2_orders o join private.v2_sellers s on s.id=o.seller_id where s.owner_id=auth.uid());
end;
$$;
create function public.v2_earnings() returns jsonb language sql security invoker set search_path='' as $$ select private.v2_earnings() $$;
revoke all on function private.v2_earnings(),public.v2_earnings() from public,anon,authenticated;


create table private.v2_wa_state(user_id uuid primary key references private.wa_links(user_id) on delete cascade,link_at timestamptz not null,lang text not null default 'en' check(lang in ('en','kn','te','hi')),token uuid not null default gen_random_uuid(),actions jsonb not null default '[]',step text not null default 'menu',action_mode text not null default 'list' check(action_mode in ('list','buttons')),snapshot jsonb not null default '{}',expires_at timestamptz not null default now());
alter table private.v2_wa_state enable row level security;
revoke all on private.v2_wa_state from public,anon,authenticated,service_role;
create function private.v2_wa_phrase(l text,k text) returns text language sql immutable set search_path='' as $$
 select coalesce(($dict${"menu":["Choose an action","ಆಯ್ಕೆ ಮಾಡಿ","ఎంచుకోండి","चुनें"],"browse":["Browse produce","ಬೆಳೆಗಳನ್ನು ನೋಡಿ","పంటలు చూడండి","उपज देखें"],"cart":["My cart","ನನ್ನ ಕಾರ್ಟ್","నా కార్ట్","मेरी कार्ट"],"orders":["My orders","ನನ್ನ ಆರ್ಡರ್‌ಗಳು","నా ఆర్డర్లు","मेरे ऑर्डर"],"earnings":["My earnings","ನನ್ನ ಆದಾಯ","నా ఆదాయం","मेरी कमाई"],"language":["Language","ಭಾಷೆ","భాష","भाषा"],"home":["Main menu","ಮುಖ್ಯ ಮೆನು","ప్రధాన మెను","मुख्य मेनू"],"next":["More produce","ಇನ್ನಷ್ಟು ಬೆಳೆ","మరిన్ని పంటలు","और उपज"],"qty":["Select quantity","ಪ್ರಮಾಣ ಆಯ್ಕೆ","పరిమాణం ఎంచుకోండి","मात्रा चुनें"],"back":["Go back","ಹಿಂದೆ","వెనుకకు","वापस"],"add":["Add to cart","ಕಾರ್ಟ್‌ಗೆ ಸೇರಿಸಿ","కార్ట్‌లో చేర్చండి","कार्ट में जोड़ें"],"remove":["Remove item","ತೆಗೆದುಹಾಕಿ","తొలగించండి","हटाएँ"],"checkout":["Checkout","ಖರೀದಿ ಮುಗಿಸಿ","చెకౌట్","चेकआउट"],"confirm":["Confirm order","ದೃಢಪಡಿಸಿ","నిర్ధారించండి","ऑर्डर पुष्टि"],"cancel":["Cancel order","ಆರ್ಡರ್ ರದ್ದು","ఆర్డర్ రద్దు","ऑर्डर रद्द"],"keep":["Keep order","ಆರ್ಡರ್ ಉಳಿಸಿ","ఆర్డర్ ఉంచండి","ऑर्डर रखें"],"address":["Enter delivery address (demo only).","ವಿತರಣಾ ವಿಳಾಸ ನಮೂದಿಸಿ.","డెలివరీ చిరునామా నమోదు చేయండి.","डिलीवरी पता लिखें (डेमो)।"],"empty":["Nothing here yet.","ಇನ್ನೂ ಏನೂ ಇಲ್ಲ.","ఇంకా ఏమీ లేదు.","अभी कुछ नहीं है।"],"expired":["This choice expired or changed. Choose again.","ಆಯ್ಕೆ ಅವಧಿ ಮುಗಿದಿದೆ.","ఎంపిక గడువు ముగిసింది.","यह विकल्प समाप्त हो गया।"],"done":["Updated successfully.","ನವೀಕರಿಸಲಾಗಿದೆ.","నవీకరించబడింది.","अपडेट हो गया।"],"received":["Confirm receipt","ಸ್ವೀಕೃತಿ ದೃಢಪಡಿಸಿ","అందినట్లు నిర్ధారించండి","प्राप्ति की पुष्टि"],"accepted":["Accept order","ಸ್ವೀಕರಿಸಿ","అంగీకరించండి","स्वीकार करें"],"packed":["Mark packed","ಪ್ಯಾಕ್ ಮಾಡಲಾಗಿದೆ","ప్యాక్ అయింది","पैक करें"],"dispatched":["Dispatch","ರವಾನಿಸಿ","పంపండి","भेजें"],"arrived":["Mark arrived","ತಲುಪಿದೆ","చేరింది","पहुँच गया"],"review":["Rate produce","ಬೆಳೆ ರೇಟಿಂಗ್","పంట రేటింగ్","उपज रेटिंग"],"farm":["My inventory (web)","ನನ್ನ ದಾಸ್ತಾನು (ವೆಬ್)","నా స్టాక్ (వెబ్)","मेरा स्टॉक (वेब)"],"subtotal":["Subtotal","ಒಟ್ಟು","మొత్తం","कुल"],"items":["items","ವಸ್ತುಗಳು","వస్తువులు","वस्तुएँ"],"nextpage":["Next page","ಮುಂದಿನ ಪುಟ","తదుపరి పేజీ","अगला पृष्ठ"],"demo":["Demo only · no real payment","ಡೆಮೊ ಮಾತ್ರ · ಪಾವತಿ ಇಲ್ಲ","డెమో మాత్రమే · చెల్లింపు లేదు","केवल डेमो · भुगतान नहीं"]}$dict$::jsonb->k)->>case l when 'kn' then 1 when 'te' then 2 when 'hi' then 3 else 0 end,k)
$$;
-- Action parameters exist only in the server-owned session; taps carry opaque, expiring IDs.
create function private.v2_wa_reply(u uuid,lang text,body text,actions jsonb,mode text default 'list',photo uuid default null,step text default 'menu',snapshot jsonb default '{}') returns jsonb
language plpgsql security definer set search_path='' as $$
declare t uuid:=gen_random_uuid();opts jsonb;
begin
 update private.v2_wa_state s set token=t,actions=v2_wa_reply.actions,action_mode=mode,step=v2_wa_reply.step,snapshot=v2_wa_reply.snapshot,expires_at=clock_timestamp()+interval '10 minutes' where user_id=u;
 select jsonb_agg(jsonb_build_object('id',case when mode='buttons' then case i when 1 then 'ac_confirm:' else 'ac_cancel:' end||t else 'ac_menu:'||t||':'||i end,'title',left(x->>'label',case when mode='buttons' then 20 else 24 end)) order by i) into opts from jsonb_array_elements(actions) with ordinality a(x,i);
 return jsonb_build_object('body',left(body,1024))||case when opts is null then '{}'::jsonb when mode='buttons' then jsonb_build_object('buttons',opts) else jsonb_build_object('list',opts,'list_label',private.v2_wa_phrase(lang,'menu')) end||case when photo is not null and mode='buttons' then jsonb_build_object('photo_lot',photo) else '{}'::jsonb end;
end $$;
create function private.v2_wa_action(l text,k text,a text,data jsonb default '{}') returns jsonb language sql immutable set search_path='' as $$ select jsonb_build_object('label',private.v2_wa_phrase(l,k),'act',a)||data $$;
create function private.v2_wa_handle(u uuid,role_name text,route text,cmd text) returns jsonb language plpgsql security definer set search_path='' as $$
declare s private.v2_wa_state%rowtype; a jsonb; act text:='menu'; l text; idx integer; t uuid; lot uuid; p record; c jsonb; x jsonb; opts jsonb; body text; after_id uuid; q numeric; price integer; rev bigint; oid uuid; next_status text; o jsonb; line jsonb; n integer;
begin
 select * into s from private.v2_wa_state where user_id=u; l:=s.lang;
 if route in ('list','button') then
  if route='list' and cmd~'^ac_menu:[0-9a-f-]{36}:[1-7]$' then t:=split_part(cmd,':',2)::uuid;idx:=split_part(cmd,':',3)::int;
  elsif route='button' and cmd~'^ac_(confirm|cancel):[0-9a-f-]{36}$' then t:=split_part(cmd,':',2)::uuid;idx:=case when cmd like 'ac_confirm:%' then 1 else 2 end;end if;
  if (route='list' and s.action_mode<>'list') or (route='button' and s.action_mode<>'buttons') or t is distinct from s.token or s.expires_at<=clock_timestamp() or idx is null or idx>jsonb_array_length(s.actions) then
   return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'expired'),jsonb_build_array(private.v2_wa_action(l,'home','menu')));
  end if;
  a:=s.actions->(idx-1);act:=a->>'act';
 elsif s.step='address' and s.expires_at>clock_timestamp() and lower(cmd) not in ('hi','hello','menu','help') then
  if length(btrim(cmd)) not between 5 and 300 then return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'address'),'[]','list',null,'address',s.snapshot);end if;
  c:=private.v2_cart();
  if (c->>'revision')::bigint<>(s.snapshot->>'revision')::bigint then raise exception 'Cart changed';end if;
  select coalesce(sum(round((v->>'quantity_kg')::numeric*(v->>'quoted_price')::numeric)),0)::text into body from jsonb_array_elements(c->'lines') v;
  return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'confirm')||E'\n'||private.v2_wa_phrase(l,'subtotal')||': ₹'||(body::numeric/100)::text||E'\n'||jsonb_array_length(c->'lines')||' '||private.v2_wa_phrase(l,'items')||E'\n'||btrim(cmd)||E'\n'||private.v2_wa_phrase(l,'demo'),
   jsonb_build_array(private.v2_wa_action(l,'confirm','confirm',jsonb_build_object('revision',c->'revision','address',btrim(cmd),'request',gen_random_uuid())),private.v2_wa_action(l,'back','cart')),'buttons');
 end if;
 if act='setlang' then l:=a->>'lang';update private.v2_wa_state set lang=l where user_id=u;act:='menu';end if;
 if act='language' then return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'language'),'[{"label":"English","act":"setlang","lang":"en"},{"label":"ಕನ್ನಡ","act":"setlang","lang":"kn"},{"label":"తెలుగు","act":"setlang","lang":"te"},{"label":"हिन्दी","act":"setlang","lang":"hi"}]');end if;
 if act='menu' then
  opts:=case role_name when 'customer' then jsonb_build_array(private.v2_wa_action(l,'browse','browse'),private.v2_wa_action(l,'cart','cart'),private.v2_wa_action(l,'orders','orders'),private.v2_wa_action(l,'language','language')) else jsonb_build_array(private.v2_wa_action(l,'orders','orders'),private.v2_wa_action(l,'earnings','earnings'),private.v2_wa_action(l,'farm','farm'),private.v2_wa_action(l,'language','language')) end;
  return private.v2_wa_reply(u,l,'AgriConnect 🌱 · '||private.v2_wa_phrase(l,'demo'),opts);
 end if;
 if act='browse' then
  after_id:=(a->>'after')::uuid;opts:='[]';n:=0;
  for p in select * from private.v2_catalogue(after_id,5) loop
   n:=n+1;after_id:=p.lot_id;
   opts:=opts||jsonb_build_array(jsonb_build_object('label',left(p.crop,10)||' · '||left(p.seller_name,11),'act','product','lot',p.lot_id));
  end loop;
  if n=5 then opts:=opts||jsonb_build_array(private.v2_wa_action(l,'next','browse',jsonb_build_object('after',after_id)));end if;
  return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,case when n=0 then 'empty' else 'browse' end),opts||jsonb_build_array(private.v2_wa_action(l,'home','menu')));
 end if;
 if act in ('product','quantity','edit') then
  lot:=(a->>'lot')::uuid;
  select l2.*,s2.display_name into p from private.v2_lots l2 join private.v2_sellers s2 on s2.id=l2.seller_id where l2.id=lot and l2.published and l2.available_kg>0;
  if not found then raise exception 'Listing unavailable';end if;
  c:=private.v2_cart();rev:=(c->>'revision')::bigint;
  if act='product' then
   return private.v2_wa_reply(u,l,left(p.crop,100)||E'\n'||left(p.display_name,100)||E'\n₹'||(p.price_paise_per_kg::numeric/100)::text||'/kg · '||p.available_kg||' kg · '||p.grade,
    jsonb_build_array(private.v2_wa_action(l,'qty','quantity',jsonb_build_object('lot',lot)),private.v2_wa_action(l,'back','browse')),'buttons',case when p.photo_path~'\.(jpg|png)$' then lot end);
  end if;
  opts:='[]';
  for q in select distinct v from unnest(array[least(1,p.available_kg),least(2,p.available_kg),least(5,p.available_kg),least(10,p.available_kg)]) v order by v loop
   if round(q*p.price_paise_per_kg)>0 then opts:=opts||jsonb_build_array(jsonb_build_object('label',q||' kg','act','setqty','lot',lot,'qty',q,'price',p.price_paise_per_kg,'revision',rev));end if;
  end loop;
  return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'qty')||' · '||p.crop||E'\n'||p.display_name||E'\n₹'||(p.price_paise_per_kg::numeric/100)::text||'/kg',opts||jsonb_build_array(private.v2_wa_action(l,'back','cart')));
 end if;
 if act='setqty' or act='remove' then
  perform private.v2_cart_set((a->>'lot')::uuid,case when act='remove' then 0 else (a->>'qty')::numeric end,(a->>'price')::integer,(a->>'revision')::bigint);act:='cart';a:='{}';
 end if;
 if act='cart' then
  c:=private.v2_cart();opts:='[]';body:=private.v2_wa_phrase(l,'cart');n:=0;
  idx:=least(16,greatest(0,coalesce((a->>'offset')::int,0)));
  if idx>=jsonb_array_length(c->'lines') then idx:=0;end if;
  select coalesce(sum(round((v->>'quantity_kg')::numeric*(v->>'quoted_price')::numeric)),0) into q from jsonb_array_elements(c->'lines') v;
  for x in select value from jsonb_array_elements(c->'lines') with ordinality v(value,i) order by i offset idx limit 4 loop
   body:=body||E'\n'||left(x->>'crop',25)||' · '||left(x->>'seller_name',20)||' · '||(x->>'quantity_kg')||' kg · ₹'||(round((x->>'quantity_kg')::numeric*(x->>'quoted_price')::numeric)/100)::text;
   opts:=opts||jsonb_build_array(jsonb_build_object('label',left(x->>'crop',12)||' · '||left(x->>'seller_name',9),'act','cartitem','lot',x->'lot_id'));n:=n+1;
  end loop;
  body:=body||E'\n'||private.v2_wa_phrase(l,'subtotal')||': ₹'||(q/100)::text||' · '||jsonb_array_length(c->'lines')||' '||private.v2_wa_phrase(l,'items');
  if idx+n<jsonb_array_length(c->'lines') then opts:=opts||jsonb_build_array(private.v2_wa_action(l,'nextpage','cart',jsonb_build_object('offset',idx+4)));end if;
  if jsonb_array_length(c->'lines')>0 then opts:=opts||jsonb_build_array(private.v2_wa_action(l,'checkout','address'));end if;
  return private.v2_wa_reply(u,l,body,opts||jsonb_build_array(private.v2_wa_action(l,'home','menu')));
 end if;
 if act='cartitem' then
  c:=private.v2_cart();select value into x from jsonb_array_elements(c->'lines') where value->>'lot_id'=a->>'lot';
  if x is null then raise exception 'Cart changed';end if;
  return private.v2_wa_reply(u,l,x->>'crop',jsonb_build_array(private.v2_wa_action(l,'qty','edit',jsonb_build_object('lot',x->'lot_id')),private.v2_wa_action(l,'remove','remove',jsonb_build_object('lot',x->'lot_id','price',x->'current_price','revision',c->'revision'))),'buttons');
 end if;
 if act='address' then c:=private.v2_cart();if jsonb_array_length(c->'lines')=0 then raise exception 'Empty cart';end if;return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'address'),jsonb_build_array(private.v2_wa_action(l,'back','cart')),'buttons',null,'address',jsonb_build_object('revision',c->'revision'));end if;
 if act='confirm' then perform private.v2_checkout((a->>'request')::uuid,(a->>'revision')::bigint,a->>'address');act:='orders';end if;
 if act='transition' then perform private.v2_transition((a->>'order')::uuid,a->>'next');act:='orders';end if;
 if act='rating' then perform private.v2_review((a->>'line')::uuid,(a->>'stars')::int);act:='orders';end if;
 if act='orders' then
  opts:='[]';for x in select value from jsonb_array_elements(private.v2_orders(null,5)) loop
   opts:=opts||jsonb_build_array(jsonb_build_object('label',left(x->>'seller_name',12)||' · '||left(x->>'status',10),'act','order','order',x->'id'));
  end loop;
  return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'orders')||' · latest 5',opts||jsonb_build_array(private.v2_wa_action(l,'home','menu')));
 end if;
 if act in ('order','cancelcheck','reviewchoose') then
  oid:=(a->>'order')::uuid;select value into o from jsonb_array_elements(private.v2_orders(null,100)) where value->>'id'=oid::text;
  if o is null then raise exception 'Order unavailable';end if;
  if act='cancelcheck' then return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'cancel')||'?',jsonb_build_array(private.v2_wa_action(l,'cancel','transition',jsonb_build_object('order',oid,'next','cancelled')),private.v2_wa_action(l,'keep','order',jsonb_build_object('order',oid))),'buttons');end if;
  if act='reviewchoose' then opts:='[]';for n in 1..5 loop opts:=opts||jsonb_build_array(jsonb_build_object('label',n||' ★','act','rating','line',a->'line','stars',n));end loop;return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'review'),opts||jsonb_build_array(private.v2_wa_action(l,'home','menu')));end if;
  body:=left(o->>'seller_name',100)||E'\n'||(o->>'status')||' · ₹'||((o->>'gross_paise')::numeric/100)::text;
  for line in select value from jsonb_array_elements(o->'lines') loop body:=body||E'\n'||left(line->>'crop',35)||' · '||(line->>'quantity_kg')||' kg';end loop;
  opts:='[]';
  if role_name='farmer' then next_status:=case o->>'status' when 'pending' then 'accepted' when 'accepted' then 'packed' when 'packed' then 'dispatched' when 'dispatched' then 'arrived' end;
   if next_status is not null then opts:=opts||jsonb_build_array(private.v2_wa_action(l,next_status,'transition',jsonb_build_object('order',oid,'next',next_status)));end if;
  elsif o->>'status'='arrived' then opts:=opts||jsonb_build_array(private.v2_wa_action(l,'received','transition',jsonb_build_object('order',oid,'next','delivered')));
  elsif o->>'status'='delivered' then
   for line in select value from jsonb_array_elements(o->'lines') where value->>'stars' is null limit 5 loop opts:=opts||jsonb_build_array(jsonb_build_object('label',left(private.v2_wa_phrase(l,'review'),12)||' '||left(line->>'crop',10),'act','reviewchoose','order',oid,'line',line->'id'));end loop;
  end if;
  if o->>'status' in ('pending','accepted') or (role_name='farmer' and o->>'status'='packed') then opts:=opts||jsonb_build_array(private.v2_wa_action(l,'cancel','cancelcheck',jsonb_build_object('order',oid)));end if;
  return private.v2_wa_reply(u,l,body,opts||jsonb_build_array(private.v2_wa_action(l,'home','menu')));
 end if;
 if act='earnings' then x:=private.v2_earnings();return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'earnings')||E'\nDelivered ₹'||((x->>'delivered_paise')::numeric/100)::text||E'\nPending ₹'||((x->>'pending_paise')::numeric/100)::text,jsonb_build_array(private.v2_wa_action(l,'home','menu')));end if;
 return private.v2_wa_reply(u,l,'https://agriconnect-q7c2.onrender.com/',jsonb_build_array(private.v2_wa_action(l,'home','menu')));
end $$;
create function private.v2_wa_prepare(p_id text,p_phone text,p_route text,p_command text) returns boolean language plpgsql security definer set search_path='' as $$
declare u uuid; linked timestamptz; role_name text; reply jsonb; old_sub text;old_claims text;
begin
 if p_id is null or p_id!~'^[a-f0-9]{64}$' or p_phone is null or p_phone!~'^[1-9][0-9]{6,14}$' or p_command is null or length(p_command)>512 or p_route is null or p_route not in ('link','guide','order','harvest','manager','button','list') then raise exception 'Invalid input';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_phone,0));
 if p_route='link' then return private.wa_relay_prepare(p_id,p_phone,p_route,p_command);end if;
 insert into public.whatsapp_webhook_receipts(message_hash) values(p_id) on conflict do nothing;if not found then return false;end if;
 select w.user_id,w.linked_at,p.account_role into u,linked,role_name from private.wa_links w join public.profiles p on p.id=w.user_id where w.phone=p_phone for share of w;
 if u is null or not coalesce(role_name in ('farmer','customer'),false) then reply:=jsonb_build_object('body','Link a farmer or customer account from your AgriConnect profile.');
 else
  insert into private.v2_wa_state(user_id,link_at,lang) values(u,linked,coalesce((select lang from private.wa_guides where user_id=u),'en')) on conflict(user_id) do update set link_at=excluded.link_at,token=gen_random_uuid(),actions='[]',step='menu',snapshot='{}',expires_at=now() where v2_wa_state.link_at is distinct from excluded.link_at;
  old_sub:=current_setting('request.jwt.claim.sub',true);old_claims:=current_setting('request.jwt.claims',true);
  perform set_config('request.jwt.claim.sub',u::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated')::text,true);
  begin reply:=private.v2_wa_handle(u,role_name,p_route,p_command);
  exception when raise_exception then reply:=private.v2_wa_reply(u,(select lang from private.v2_wa_state where user_id=u),'Stock, price or order changed. Refresh and choose again.',jsonb_build_array(jsonb_build_object('label','Main menu','act','menu')));end;
  perform set_config('request.jwt.claim.sub',coalesce(old_sub,''),true);perform set_config('request.jwt.claims',coalesce(old_claims,'{}'),true);
 end if;
 insert into private.wa_relay_outbox(message_hash,phone_hash,phone,link_user,link_at,link_role,reply) values(p_id,encode(sha256(convert_to(p_phone,'UTF8')),'hex'),p_phone,u,linked,role_name,reply);
 return true;
end $$;
create function public.v2_wa_prepare(p_id text,p_phone text,p_route text,p_command text) returns boolean language sql security invoker set search_path='' as $$select private.v2_wa_prepare(p_id,p_phone,p_route,p_command)$$;
-- Only sign the exact currently published product for a linked customer.
create function private.v2_wa_photo(p_phone text,p_lot uuid) returns text language sql stable security definer set search_path='' as $$
 select l.photo_path from private.v2_lots l where l.id=p_lot and l.published and l.available_kg>0 and l.photo_path~'\.(jpg|png)$' and exists(select 1 from private.wa_links w join public.profiles p on p.id=w.user_id where w.phone=p_phone and p.account_role='customer')
$$;
create function public.v2_wa_photo(p_phone text,p_lot uuid) returns text language sql security invoker set search_path='' as $$select private.v2_wa_photo(p_phone,p_lot)$$;
revoke all on function private.v2_wa_phrase(text,text),private.v2_wa_action(text,text,text,jsonb),private.v2_wa_reply(uuid,text,text,jsonb,text,uuid,text,jsonb),private.v2_wa_handle(uuid,text,text,text),private.v2_wa_prepare(text,text,text,text),public.v2_wa_prepare(text,text,text,text),private.v2_wa_photo(text,uuid),public.v2_wa_photo(text,uuid) from public,anon,authenticated,service_role;
grant execute on function private.v2_wa_prepare(text,text,text,text),public.v2_wa_prepare(text,text,text,text),private.v2_wa_photo(text,uuid),public.v2_wa_photo(text,uuid) to service_role;
create function private.v2_wa_cleanup() returns void language sql security definer set search_path='' as $$
 update private.v2_wa_state set actions='[]',snapshot='{}',step='menu' where expires_at<=clock_timestamp() and (actions<>'[]' or snapshot<>'{}' or step<>'menu')
$$;
create function public.v2_wa_cleanup() returns void language sql security invoker set search_path='' as $$select private.v2_wa_cleanup()$$;
revoke all on function private.v2_wa_cleanup(),public.v2_wa_cleanup() from public,anon,authenticated,service_role;
grant execute on function private.v2_wa_cleanup(),public.v2_wa_cleanup() to service_role;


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

create function public.v2_report_listing(p_lot uuid,p_reason text) returns void language sql security invoker set search_path='' as $$select private.v2_report_listing(p_lot,p_reason)$$;
revoke all on function public.v2_report_listing(uuid,text),private.v2_report_listing(uuid,text) from public,anon,authenticated,service_role;

create function public.v2_operator_overview() returns jsonb language sql security invoker set search_path='' as $$select private.v2_operator_overview()$$;
revoke all on function public.v2_operator_overview(),private.v2_operator_overview() from public,anon,authenticated,service_role;

create function public.v2_operator_decide(p_report uuid,p_hold boolean,p_reason text) returns void language sql security invoker set search_path='' as $$select private.v2_operator_decide(p_report,p_hold,p_reason)$$;
revoke all on function public.v2_operator_decide(uuid,boolean,text),private.v2_operator_decide(uuid,boolean,text) from public,anon,authenticated,service_role;

create function public.v2_operator_release(p_lot uuid,p_reason text) returns void language sql security invoker set search_path='' as $$select private.v2_operator_release(p_lot,p_reason)$$;
revoke all on function public.v2_operator_release(uuid,text),private.v2_operator_release(uuid,text) from public,anon,authenticated,service_role;

grant execute on function private.v2_can_read_photo(text),private.v2_owns_photo_namespace(text) to authenticated;
