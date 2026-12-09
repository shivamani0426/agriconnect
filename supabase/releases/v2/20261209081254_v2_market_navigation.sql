-- Add searchable, paged reads to the released marketplace.
create function private.v2_search_catalogue(p_query text, p_after uuid, p_limit integer)
returns table(lot_id uuid,seller_id uuid,seller_name text,crop text,declared_grade text,
              harvest_date date,price_paise_per_kg integer,available_kg numeric,has_photo boolean)
language sql stable security definer set search_path='' as $$
 select l.id,s.id,s.display_name,l.crop,l.grade,l.harvest_date,l.price_paise_per_kg,
        l.available_kg,l.photo_path is not null
 from private.v2_lots l
 join private.v2_sellers s on s.id=l.seller_id
 where auth.uid() is not null and private.account_role() in ('farmer','customer')
   and l.published and l.available_kg>0
   and (p_after is null or l.id>p_after)
   and strpos(lower(l.crop || ' ' || s.display_name),lower(left(btrim(coalesce(p_query,'')),100)))>0
 order by l.id
 limit least(100,greatest(1,coalesce(p_limit,50)))
$$;

create function public.v2_search_catalogue(p_query text, p_after uuid, p_limit integer)
returns table(lot_id uuid,seller_id uuid,seller_name text,crop text,declared_grade text,
              harvest_date date,price_paise_per_kg integer,available_kg numeric,has_photo boolean)
language sql stable security invoker set search_path='' as $$
 select * from private.v2_search_catalogue(p_query,p_after,p_limit)
$$;

create or replace function private.v2_catalogue(p_after uuid default null,p_limit integer default 50)
returns table(lot_id uuid,seller_id uuid,seller_name text,crop text,declared_grade text,
              harvest_date date,price_paise_per_kg integer,available_kg numeric,has_photo boolean)
language sql stable security definer set search_path='' as $$
 select * from private.v2_search_catalogue(null,p_after,p_limit)
$$;

create index v2_checkouts_customer_history on private.v2_checkouts(customer_id,created_at desc);

create function private.v2_order_history(p_before timestamptz, p_after_id uuid, p_limit integer, p_order uuid)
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

create function public.v2_order_history(p_before timestamptz, p_after_id uuid, p_limit integer)
returns jsonb language sql stable security invoker set search_path='' as $$
 select private.v2_order_history(p_before,p_after_id,p_limit,null)
$$;

-- Preserve the previous timestamp-only inclusive cursor for older clients.
create or replace function private.v2_orders(p_before timestamptz,p_limit integer)
returns jsonb language sql security definer set search_path='' as $$
 select private.v2_order_history(p_before,null,p_limit,null)
$$;

revoke all on function private.v2_search_catalogue(text,uuid,integer),
 public.v2_search_catalogue(text,uuid,integer),
 private.v2_order_history(timestamptz,uuid,integer,uuid),
 public.v2_order_history(timestamptz,uuid,integer)
from public,anon,authenticated,service_role;

grant execute on function private.v2_search_catalogue(text,uuid,integer),
 public.v2_search_catalogue(text,uuid,integer),
 private.v2_order_history(timestamptz,uuid,integer,uuid),
 public.v2_order_history(timestamptz,uuid,integer)
to authenticated;

-- Keep the existing linked-account and opaque-action dispatcher. Only its
-- history and order detail reads change; old action payloads still work.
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
  return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'orders'),opts||jsonb_build_array(private.v2_wa_action(l,'home','menu')));
 end if;
 if act in ('order','cancelcheck','reviewchoose') then
  oid:=(a->>'order')::uuid;o:=private.v2_order_history(null,null,1,oid)->0;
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

notify pgrst, 'reload schema';
