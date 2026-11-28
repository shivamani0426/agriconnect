begin;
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
grant execute on function private.v2_cart(),public.v2_cart() to authenticated;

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
grant execute on function private.v2_cart_set(uuid,numeric,integer,bigint),public.v2_cart_set(uuid,numeric,integer,bigint) to authenticated;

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
grant execute on function private.v2_checkout(uuid,bigint,text),public.v2_checkout(uuid,bigint,text) to authenticated;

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
grant execute on function private.v2_transition(uuid,text),public.v2_transition(uuid,text) to authenticated;

create function private.v2_orders(p_before timestamptz,p_limit integer) returns jsonb language plpgsql security definer set search_path='' as $$
declare u uuid:=auth.uid();
begin
 if u is null or not coalesce(private.account_role() in ('farmer','customer'),false) then raise exception 'Sign in required';end if;
 return coalesce((select jsonb_agg(x.obj order by x.created_at desc,x.id) from (select c.created_at,o.id,jsonb_build_object('id',o.id,'status',o.status,'seller_name',s.display_name,'address',case when o.status not in ('cancelled','delivered') then c.address else null end,'gross_paise',o.gross_paise,'farmer_paise',o.farmer_paise,'platform_paise',o.platform_paise,'payment_status',o.payment_status,'created_at',c.created_at,'lines',(select jsonb_agg(jsonb_build_object('id',l.id,'crop',l.crop,'grade',l.grade,'quantity_kg',l.quantity_kg,'price_paise',l.price_paise,'gross_paise',l.gross_paise,'stars',r.stars) order by l.id) from private.v2_order_lines l left join private.v2_reviews r on r.line_id=l.id where l.order_id=o.id)) obj from private.v2_orders o join private.v2_checkouts c on c.id=o.checkout_id join private.v2_sellers s on s.id=o.seller_id where ((private.account_role()='customer' and c.customer_id=u) or (private.account_role()='farmer' and s.owner_id=u)) and (p_before is null or c.created_at<=p_before) order by c.created_at desc,o.id limit least(100,greatest(1,coalesce(p_limit,50)))) x),'[]'::jsonb);
end;
$$;
create function public.v2_orders(p_before timestamptz,p_limit integer) returns jsonb language sql security invoker set search_path='' as $$ select private.v2_orders(p_before,p_limit) $$;
revoke all on function private.v2_orders(timestamptz,integer),public.v2_orders(timestamptz,integer) from public,anon,authenticated;
grant execute on function private.v2_orders(timestamptz,integer),public.v2_orders(timestamptz,integer) to authenticated;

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
grant execute on function private.v2_review(uuid,integer),public.v2_review(uuid,integer) to authenticated;

create function private.v2_rankings() returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(private.account_role() in ('farmer','customer'),false) then raise exception 'Sign in required';end if;
 return jsonb_build_object('top_selling',coalesce((select jsonb_agg(to_jsonb(x) order by x.delivered_orders desc,x.seller_id) from (select s.id seller_id,s.display_name,count(*) delivered_orders from private.v2_orders o join private.v2_sellers s on s.id=o.seller_id where o.status='delivered' group by s.id,s.display_name order by count(*) desc,s.id limit 20) x),'[]'::jsonb),'top_rated',coalesce((select jsonb_agg(to_jsonb(y) order by y.rating desc,y.buyers desc,y.seller_id) from (select s.id seller_id,s.display_name,round(avg(r.stars),2) rating,count(distinct c.customer_id) buyers from private.v2_reviews r join private.v2_order_lines l on l.id=r.line_id join private.v2_orders o on o.id=l.order_id join private.v2_checkouts c on c.id=o.checkout_id join private.v2_sellers s on s.id=o.seller_id where o.status='delivered' group by s.id,s.display_name having count(distinct c.customer_id)>=3 order by rating desc,buyers desc,s.id limit 20) y),'[]'::jsonb));
end;
$$;
create function public.v2_rankings() returns jsonb language sql security invoker set search_path='' as $$ select private.v2_rankings() $$;
revoke all on function private.v2_rankings(),public.v2_rankings() from public,anon,authenticated;
grant execute on function private.v2_rankings(),public.v2_rankings() to authenticated;

create function private.v2_earnings() returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or private.account_role() is distinct from 'farmer' then raise exception 'Farmer account required';end if;
 return (select jsonb_build_object('delivered_paise',coalesce(sum(o.farmer_paise) filter(where o.status='delivered'),0),'pending_paise',coalesce(sum(o.farmer_paise) filter(where o.status not in ('delivered','cancelled')),0),'cancelled_paise',coalesce(sum(o.gross_paise) filter(where o.status='cancelled'),0)) from private.v2_orders o join private.v2_sellers s on s.id=o.seller_id where s.owner_id=auth.uid());
end;
$$;
create function public.v2_earnings() returns jsonb language sql security invoker set search_path='' as $$ select private.v2_earnings() $$;
revoke all on function private.v2_earnings(),public.v2_earnings() from public,anon,authenticated;
grant execute on function private.v2_earnings(),public.v2_earnings() to authenticated;
commit;
