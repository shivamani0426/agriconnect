-- Collect demo order disputes without moving money or rewriting order history.
create table private.v2_order_disputes (
 order_id uuid primary key references private.v2_orders(id),
 category text not null check (category in ('not_received','wrong_items','quality','other')),
 details text not null check (length(details) between 5 and 500),
 status text not null default 'open' check (status in ('open','responded','resolved')),
 created_at timestamptz not null default clock_timestamp(),
 closed_at timestamptz,
 resolution text,
 check (
  (status='open' and closed_at is null and resolution is null)
  or (status in ('responded','resolved') and resolution is not null and length(resolution) between 5 and 300
      and (closed_at is not null)=(status='resolved'))
 )
);
alter table private.v2_order_disputes enable row level security;
revoke all on private.v2_order_disputes from public,anon,authenticated,service_role;

create table private.v2_order_dispute_events (
 id bigint generated always as identity primary key,
 order_id uuid not null references private.v2_order_disputes(order_id),
 actor_id uuid not null references public.profiles(id),
 event text not null check (event in ('opened','responded','accepted','reopened')),
 note text,
 created_at timestamptz not null default clock_timestamp()
);
alter table private.v2_order_dispute_events enable row level security;
revoke all on private.v2_order_dispute_events from public,anon,authenticated,service_role;
create index v2_dispute_events_order on private.v2_order_dispute_events(order_id,id);

create function private.v2_open_order_dispute(p_order uuid,p_category text,p_details text)
returns void language plpgsql security definer set search_path='' as $$
declare
 order_status text;
 previous private.v2_order_disputes%rowtype;
begin
 if auth.uid() is null or private.account_role() is distinct from 'customer' then
  raise exception 'Customer account required';
 end if;
 if p_category is null or p_category not in ('not_received','wrong_items','quality','other')
    or p_details is null or length(btrim(p_details)) not between 5 and 500 then
  raise exception 'Choose an issue and enter 5 to 500 characters';
 end if;
 select o.status into order_status
 from private.v2_orders o
 join private.v2_checkouts c on c.id=o.checkout_id
 where o.id=p_order and c.customer_id=auth.uid()
 for update of o;
 if not found or order_status not in ('dispatched','arrived','delivered') then
  raise exception 'Order is unavailable for dispute';
 end if;
 select * into previous from private.v2_order_disputes where order_id=p_order;
 if found then
  if previous.category=p_category and previous.details=btrim(p_details) then return; end if;
  raise exception 'A dispute already exists for this order';
 end if;
 insert into private.v2_order_disputes(order_id,category,details) values(p_order,p_category,btrim(p_details));
 insert into private.v2_order_dispute_events(order_id,actor_id,event) values(p_order,auth.uid(),'opened');
end;
$$;

create function private.v2_respond_order_dispute(p_order uuid,p_response text)
returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or private.account_role() is distinct from 'farmer' then
  raise exception 'Farmer account required';
 end if;
 if p_response is null or length(btrim(p_response)) not between 5 and 300 then
  raise exception 'Enter a response between 5 and 300 characters';
 end if;
 perform 1 from private.v2_orders o join private.v2_sellers s on s.id=o.seller_id
 where o.id=p_order and s.owner_id=auth.uid() for update of o;
 if not found then raise exception 'Order is unavailable for dispute'; end if;
 update private.v2_order_disputes set status='responded',resolution=btrim(p_response)
 where order_id=p_order and status='open';
 if not found then raise exception 'Open order issue unavailable'; end if;
 insert into private.v2_order_dispute_events(order_id,actor_id,event,note)
 values(p_order,auth.uid(),'responded',btrim(p_response));
end;
$$;

create function private.v2_decide_order_response(p_order uuid,p_accept boolean,p_response text)
returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or private.account_role() is distinct from 'customer' then
  raise exception 'Customer account required';
 end if;
 if p_accept is null or p_response is null then raise exception 'Choose an outcome'; end if;
 perform 1 from private.v2_orders o join private.v2_checkouts c on c.id=o.checkout_id
 where o.id=p_order and c.customer_id=auth.uid() for update of o;
 if not found then raise exception 'Order is unavailable for dispute'; end if;
 update private.v2_order_disputes
 set status=case when p_accept then 'resolved' else 'open' end,
     resolution=case when p_accept then resolution end,
     closed_at=case when p_accept then clock_timestamp() end
 where order_id=p_order and status='responded' and resolution=p_response;
 if not found then raise exception 'The farmer’s response has changed. Refresh this order.'; end if;
 insert into private.v2_order_dispute_events(order_id,actor_id,event)
 values(p_order,auth.uid(),case when p_accept then 'accepted' else 'reopened' end);
end;
$$;

create function private.v2_guard_disputed_receipt()
returns trigger language plpgsql set search_path='' as $$
begin
 if exists(select 1 from private.v2_order_disputes where order_id=new.id and status<>'resolved') then
  raise exception 'Receipt is on hold while this order dispute is open';
 end if;
 return new;
end;
$$;
create trigger v2_guard_disputed_receipt before update of status on private.v2_orders
for each row when (new.status='delivered' and old.status is distinct from new.status)
execute function private.v2_guard_disputed_receipt();

create or replace function private.v2_review(p_line uuid,p_stars integer)
returns void language plpgsql security definer set search_path='' as $$
declare order_key uuid;
begin
 if auth.uid() is null or private.account_role() is distinct from 'customer' or p_stars is null or p_stars not between 1 and 5 then
  raise exception 'Valid customer rating required';
 end if;
 select o.id into order_key
 from private.v2_order_lines l
 join private.v2_orders o on o.id=l.order_id
 join private.v2_checkouts c on c.id=o.checkout_id
 where l.id=p_line and o.status='delivered' and c.customer_id=auth.uid()
 for update of o;
 if not found then raise exception 'Review available only after confirming receipt'; end if;
 if exists(select 1 from private.v2_order_disputes where order_id=order_key and status<>'resolved') then
  raise exception 'Review is on hold while this order dispute is open';
 end if;
 insert into private.v2_reviews(line_id,stars) values(p_line,p_stars) on conflict(line_id) do nothing;
 if not exists(select 1 from private.v2_reviews where line_id=p_line and stars=p_stars) then
  raise exception 'Review already submitted';
 end if;
end;
$$;

create or replace function private.v2_rankings()
returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not coalesce(private.account_role() in ('farmer','customer'),false) then
  raise exception 'Sign in required';
 end if;
 return (
  with eligible as (
   select o.id,o.seller_id,c.customer_id from private.v2_orders o
   join private.v2_checkouts c on c.id=o.checkout_id
   where o.status='delivered' and not exists(
    select 1 from private.v2_order_disputes d where d.order_id=o.id and d.status<>'resolved')
  ), selling as (
   select s.id as seller_id,s.display_name,count(*) as delivered_orders
   from eligible e join private.v2_sellers s on s.id=e.seller_id
   group by s.id,s.display_name order by delivered_orders desc,s.id limit 20
  ), buyer_ratings as (
   select e.seller_id,e.customer_id,avg(r.stars) as rating
   from eligible e
   join private.v2_order_lines l on l.order_id=e.id
   join private.v2_reviews r on r.line_id=l.id
   group by e.seller_id,e.customer_id
  ), rated as (
   select s.id as seller_id,s.display_name,round(avg(b.rating),2) as rating,count(*) as buyers
   from buyer_ratings b join private.v2_sellers s on s.id=b.seller_id
   group by s.id,s.display_name having count(*)>=3
   order by rating desc,buyers desc,s.id limit 20
  )
  select jsonb_build_object(
   'top_selling',coalesce((select jsonb_agg(to_jsonb(s) order by s.delivered_orders desc,s.seller_id) from selling s),'[]'::jsonb),
   'top_rated',coalesce((select jsonb_agg(to_jsonb(r) order by r.rating desc,r.buyers desc,r.seller_id) from rated r),'[]'::jsonb)
  )
 );
end;
$$;

create function public.v2_open_order_dispute(p_order uuid,p_category text,p_details text)
returns void language sql security invoker set search_path='' as $$
 select private.v2_open_order_dispute(p_order,p_category,p_details)
$$;
create function public.v2_respond_order_dispute(p_order uuid,p_response text)
returns void language sql security invoker set search_path='' as $$
 select private.v2_respond_order_dispute(p_order,p_response)
$$;
create function public.v2_decide_order_response(p_order uuid,p_accept boolean,p_response text)
returns void language sql security invoker set search_path='' as $$
 select private.v2_decide_order_response(p_order,p_accept,p_response)
$$;

revoke all on function private.v2_guard_disputed_receipt() from public,anon,authenticated,service_role;
revoke all on function private.v2_open_order_dispute(uuid,text,text),public.v2_open_order_dispute(uuid,text,text),
 private.v2_respond_order_dispute(uuid,text),public.v2_respond_order_dispute(uuid,text),
 private.v2_decide_order_response(uuid,boolean,text),public.v2_decide_order_response(uuid,boolean,text)
from public,anon,authenticated,service_role;
grant execute on function private.v2_open_order_dispute(uuid,text,text),public.v2_open_order_dispute(uuid,text,text),
 private.v2_respond_order_dispute(uuid,text),public.v2_respond_order_dispute(uuid,text),
 private.v2_decide_order_response(uuid,boolean,text),public.v2_decide_order_response(uuid,boolean,text)
to authenticated;

-- Only the already-authorized order projection can expose dispute status.
create or replace function private.v2_order_history(p_before timestamptz, p_after_id uuid, p_limit integer, p_order uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
 u uuid:=auth.uid();
 account_kind text:=private.account_role();
begin
 if u is null or account_kind is null or account_kind not in ('farmer','customer') then
  raise exception 'Sign in required';
 end if;

 return coalesce((
  select jsonb_agg(jsonb_build_object(
   'id', page.id,
   'status', page.status,
   'seller_name', page.display_name,
   'address', case when page.status not in ('cancelled','delivered') then page.address end,
   'gross_paise', page.gross_paise,
   'farmer_paise', page.farmer_paise,
   'platform_paise', page.platform_paise,
   'payment_status', page.payment_status,
   'created_at', page.created_at,
   'dispute', (select jsonb_build_object('category',d.category,'status',d.status,
     'details',d.details,'resolution',d.resolution)
     from private.v2_order_disputes d where d.order_id=page.id),
   'lines', (
    select jsonb_agg(jsonb_build_object(
      'id', l.id, 'crop', l.crop, 'grade', l.grade,
      'quantity_kg', l.quantity_kg, 'price_paise', l.price_paise,
      'gross_paise', l.gross_paise, 'stars', r.stars
     ) order by l.id)
    from private.v2_order_lines l
    left join private.v2_reviews r on r.line_id=l.id
    where l.order_id=page.id
   )
  ) order by page.created_at desc,page.id)
  from (
   select o.id,o.status,o.gross_paise,o.farmer_paise,o.platform_paise,o.payment_status,
          c.created_at,c.address,s.display_name
   from private.v2_orders o
   join private.v2_checkouts c on c.id=o.checkout_id
   join private.v2_sellers s on s.id=o.seller_id
   where ((account_kind='customer' and c.customer_id=u) or (account_kind='farmer' and s.owner_id=u))
     and (p_order is null or o.id=p_order)
     and (p_before is null or c.created_at<p_before
          or (c.created_at=p_before and (p_after_id is null or o.id>p_after_id)))
   order by c.created_at desc,o.id
   limit least(100,greatest(1,coalesce(p_limit,50)))
  ) page
 ),'[]'::jsonb);
end;
$$;

create or replace function private.v2_wa_handle(u uuid,role_name text,route text,cmd text) returns jsonb language plpgsql security definer set search_path='' as $$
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
  c:=private.v2_order_history((a->>'before')::timestamptz,(a->>'after')::uuid,6,null);
  opts:='[]';
  for x in select value from jsonb_array_elements(c) with ordinality page(value,i) where i<=5 order by i loop
   opts:=opts||jsonb_build_array(jsonb_build_object('label',left(x->>'seller_name',12)||' · '||left(x->>'status',10),'act','order','order',x->'id'));
  end loop;
  if jsonb_array_length(c)>5 then
   opts:=opts||jsonb_build_array(private.v2_wa_action(l,'nextpage','orders',
    jsonb_build_object('before',c->4->'created_at','after',c->4->'id')));
  end if;
  body:=private.v2_wa_phrase(l,'orders');
  if jsonb_array_length(c)=0 then
   body:=body||E'\n'||case l when 'kn' then 'ಇನ್ನೂ ಯಾವುದೇ ಆರ್ಡರ್‌ಗಳಿಲ್ಲ.' when 'te' then 'ఇంకా ఆర్డర్లు లేవు.' when 'hi' then 'अभी कोई ऑर्डर नहीं है।' else 'No orders yet.' end;
  end if;
  return private.v2_wa_reply(u,l,body,opts||jsonb_build_array(private.v2_wa_action(l,'home','menu')));
 end if;
 if act in ('order','cancelcheck','reviewchoose') then
  oid:=(a->>'order')::uuid;o:=private.v2_order_history(null,null,1,oid)->0;
  if o is null then raise exception 'Order unavailable';end if;
  if act='cancelcheck' then return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'cancel')||'?',jsonb_build_array(private.v2_wa_action(l,'cancel','transition',jsonb_build_object('order',oid,'next','cancelled')),private.v2_wa_action(l,'keep','order',jsonb_build_object('order',oid))),'buttons');end if;
  if act='reviewchoose' then opts:='[]';for n in 1..5 loop opts:=opts||jsonb_build_array(jsonb_build_object('label',n||' ★','act','rating','line',a->'line','stars',n));end loop;return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'review'),opts||jsonb_build_array(private.v2_wa_action(l,'home','menu')));end if;
  body:=left(o->>'seller_name',100)||E'\n'||(o->>'status')||' · ₹'||((o->>'gross_paise')::numeric/100)::text;
  for line in select value from jsonb_array_elements(o->'lines') loop body:=body||E'\n'||left(line->>'crop',35)||' · '||(line->>'quantity_kg')||' kg';end loop;
  opts:='[]';
  if o->'dispute'->>'status' in ('open','responded') then
   body:=body||E'\n'||case l when 'kn' then 'ಆರ್ಡರ್ ಸಮಸ್ಯೆಯ ಪರಿಶೀಲನೆ ನಡೆಯುತ್ತಿದೆ.' when 'te' then 'ఆర్డర్ సమస్యను పరిశీలిస్తున్నారు.' when 'hi' then 'ऑर्डर की समस्या की समीक्षा जारी है।' else 'Order issue under review.' end;
  end if;
  if role_name='farmer' then next_status:=case o->>'status' when 'pending' then 'accepted' when 'accepted' then 'packed' when 'packed' then 'dispatched' when 'dispatched' then 'arrived' end;
   if next_status is not null then opts:=opts||jsonb_build_array(private.v2_wa_action(l,next_status,'transition',jsonb_build_object('order',oid,'next',next_status)));end if;
  elsif o->>'status'='arrived' and coalesce(o->'dispute'->>'status','resolved')='resolved' then opts:=opts||jsonb_build_array(private.v2_wa_action(l,'received','transition',jsonb_build_object('order',oid,'next','delivered')));
  elsif o->>'status'='delivered' and coalesce(o->'dispute'->>'status','resolved')='resolved' then
   for line in select value from jsonb_array_elements(o->'lines') where value->>'stars' is null limit 5 loop opts:=opts||jsonb_build_array(jsonb_build_object('label',left(private.v2_wa_phrase(l,'review'),12)||' '||left(line->>'crop',10),'act','reviewchoose','order',oid,'line',line->'id'));end loop;
  end if;
  if o->>'status' in ('pending','accepted') or (role_name='farmer' and o->>'status'='packed') then opts:=opts||jsonb_build_array(private.v2_wa_action(l,'cancel','cancelcheck',jsonb_build_object('order',oid)));end if;
  return private.v2_wa_reply(u,l,body,opts||jsonb_build_array(private.v2_wa_action(l,'home','menu')));
 end if;
 if act='earnings' then x:=private.v2_earnings();return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'earnings')||E'\nDelivered ₹'||((x->>'delivered_paise')::numeric/100)::text||E'\nPending ₹'||((x->>'pending_paise')::numeric/100)::text,jsonb_build_array(private.v2_wa_action(l,'home','menu')));end if;
 return private.v2_wa_reply(u,l,'https://agriconnect-q7c2.onrender.com/',jsonb_build_array(private.v2_wa_action(l,'home','menu')));
end $$;

notify pgrst, 'reload schema';
