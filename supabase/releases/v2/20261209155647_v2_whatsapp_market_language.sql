-- Localize marketplace status, earnings and recovery text for linked WhatsApp users.
create function private.v2_wa_market_text(lang text, key text) returns text
language sql immutable set search_path='' as $$
 select ($messages${
  "status_pending":["Pending","ಬಾಕಿ","పెండింగ్","लंबित"],
  "status_accepted":["Accepted","ಸ್ವೀಕರಿಸಲಾಗಿದೆ","అంగీకరించారు","स्वीकृत"],
  "status_packed":["Packed","ಪ್ಯಾಕ್ ಆಗಿದೆ","ప్యాక్ చేశారు","पैक हो गया"],
  "status_dispatched":["Dispatched","ರವಾನೆಯಾಗಿದೆ","పంపించారు","भेज दिया"],
  "status_arrived":["Arrived","ತಲುಪಿದೆ","చేరింది","पहुँच गया"],
  "status_delivered":["Delivered","ವಿತರಿಸಲಾಗಿದೆ","అందించారు","पहुँचा दिया"],
  "status_cancelled":["Cancelled","ರದ್ದಾಗಿದೆ","రద్దయింది","रद्द"],
  "earnings_delivered":["Delivered","ವಿತರಿಸಿದ ಆರ್ಡರ್‌ಗಳು","అందించిన ఆర్డర్లు","पहुँचाए गए ऑर्डर"],
  "earnings_pending":["Pending","ಬಾಕಿ ಆರ್ಡರ್‌ಗಳು","పెండింగ్ ఆర్డర్లు","लंबित ऑर्डर"],
  "empty_orders":["No orders yet.","ಇನ್ನೂ ಯಾವುದೇ ಆರ್ಡರ್‌ಗಳಿಲ್ಲ.","ఇంకా ఆర్డర్లు లేవు.","अभी कोई ऑर्डर नहीं है।"],
  "order_issue":["Order issue under review.","ಆರ್ಡರ್ ಸಮಸ್ಯೆಯ ಪರಿಶೀಲನೆ ನಡೆಯುತ್ತಿದೆ.","ఆర్డర్ సమస్యను పరిశీలిస్తున్నారు.","ऑर्डर की समस्या की समीक्षा जारी है।"],
  "changed":["Stock, price or order changed. Refresh and choose again.","ದಾಸ್ತಾನು, ಬೆಲೆ ಅಥವಾ ಆರ್ಡರ್ ಬದಲಾಗಿದೆ. ಮುಖ್ಯ ಮೆನುವಿನಿಂದ ಮತ್ತೆ ಆಯ್ಕೆ ಮಾಡಿ.","స్టాక్, ధర లేదా ఆర్డర్ మారింది. ప్రధాన మెను నుంచి మళ్లీ ఎంచుకోండి.","स्टॉक, कीमत या ऑर्डर बदल गया है। मुख्य मेनू से फिर चुनें।"]
 }$messages$::jsonb->key)->>case lang when 'kn' then 1 when 'te' then 2 when 'hi' then 3 else 0 end
$$;
revoke all on function private.v2_wa_market_text(text,text) from public,anon,authenticated,service_role;

create or replace function private.v2_wa_handle(u uuid,role_name text,route text,cmd text) returns jsonb language plpgsql security definer set search_path='' as $$
declare s private.v2_wa_state%rowtype; a jsonb; act text:='menu'; l text; idx integer; t uuid; lot uuid; p record; c jsonb; x jsonb; opts jsonb; body text; after_id uuid; q numeric; price integer; rev bigint; oid uuid; next_status text; o jsonb; line jsonb; n integer; review_after uuid; last_review_line uuid; status_text text;
begin
 select * into s from private.v2_wa_state where user_id=u; l:=s.lang;
 if route in ('list','button') then
  if route='list' and cmd~'^ac_menu:[0-9a-f-]{36}:[1-7]$' then t:=split_part(cmd,':',2)::uuid;idx:=split_part(cmd,':',3)::int;
  elsif route='button' and cmd~'^ac_(confirm|cancel):[0-9a-f-]{36}$' then t:=split_part(cmd,':',2)::uuid;idx:=case when cmd like 'ac_confirm:%' then 1 else 2 end;end if;
  if (route='list' and s.action_mode<>'list') or (route='button' and s.action_mode<>'buttons') or t is distinct from s.token or s.expires_at<=clock_timestamp() or idx is null or idx>jsonb_array_length(s.actions) then
   return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'expired'),jsonb_build_array(private.v2_wa_action(l,'home','menu')));
  end if;
  a:=s.actions->(idx-1);act:=a->>'act';
 elsif role_name='farmer' and lower(cmd)='publish' then
  act:='publish_start';
 elsif role_name='farmer' and s.step='publish' and s.expires_at>clock_timestamp() and lower(cmd) not in ('hi','hello','menu','help') then
  return private.v2_wa_publish_preview(u,l,cmd);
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
  opts:=case role_name when 'customer' then jsonb_build_array(private.v2_wa_action(l,'browse','browse'),private.v2_wa_action(l,'cart','cart'),private.v2_wa_action(l,'orders','orders'),private.v2_wa_action(l,'language','language')) else jsonb_build_array(jsonb_build_object('label',private.v2_wa_publish_text(l,'start'),'act','publish_start'),private.v2_wa_action(l,'orders','orders'),private.v2_wa_action(l,'earnings','earnings'),private.v2_wa_action(l,'farm','farm'),private.v2_wa_action(l,'language','language')) end;
  return private.v2_wa_reply(u,l,'AgriConnect 🌱 · '||private.v2_wa_phrase(l,'demo'),opts);
 end if;
 if act='publish_start' and role_name='farmer' then
  if not exists(select 1 from private.v2_sellers where owner_id=u) then
   return private.v2_wa_reply(u,l,private.v2_wa_publish_text(l,'seller')||E'\nhttps://agriconnect-q7c2.onrender.com/',jsonb_build_array(private.v2_wa_action(l,'home','menu')));
  end if;
  return private.v2_wa_publish_prompt(u,l);
 end if;
 if act='publish_confirm' and role_name='farmer' then
  if a ? 'photo' then
   perform 1 from private.v2_wa_publish_photos j where j.message_hash=a->>'photo_message'
    and j.user_id=u and j.link_at=s.link_at and j.path=a->>'photo' and j.expires_at>clock_timestamp()
    for update;
   if not found then raise exception 'Photo draft expired'; end if;
  end if;
  perform private.v2_publish_lot(a->>'crop',a->>'grade',(a->>'date')::date,(a->>'price')::integer,
   (a->>'kg')::numeric,(a->>'request')::uuid,a->>'photo');
  delete from private.v2_wa_publish_photos where message_hash=a->>'photo_message' and user_id=u;
  return private.v2_wa_reply(u,l,private.v2_wa_publish_text(l,'done')||E'\n'||(a->>'crop'),
   jsonb_build_array(private.v2_wa_action(l,'farm','farm'),private.v2_wa_action(l,'home','menu')));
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
 if act='rating' then
  perform private.v2_review((a->>'line')::uuid,(a->>'stars')::int);
  act:=case when a ? 'order' then 'order' else 'orders' end;
 end if;
 if act='orders' then
  c:=private.v2_order_history((a->>'before')::timestamptz,(a->>'after')::uuid,6,null);
  opts:='[]';
  for x in select value from jsonb_array_elements(c) with ordinality page(value,i) where i<=5 order by i loop
   status_text:=private.v2_wa_market_text(l,'status_'||(x->>'status'));
   opts:=opts||jsonb_build_array(jsonb_build_object('label',left(x->>'seller_name',21-char_length(status_text))||' · '||status_text,'act','order','order',x->'id'));
  end loop;
  if jsonb_array_length(c)>5 then
   opts:=opts||jsonb_build_array(private.v2_wa_action(l,'nextpage','orders',
    jsonb_build_object('before',c->4->'created_at','after',c->4->'id')));
  end if;
  body:=private.v2_wa_phrase(l,'orders');
  if jsonb_array_length(c)=0 then
   body:=body||E'\n'||private.v2_wa_market_text(l,'empty_orders');
  end if;
  return private.v2_wa_reply(u,l,body,opts||jsonb_build_array(private.v2_wa_action(l,'home','menu')));
 end if;
 if act in ('order','cancelcheck','reviewchoose','reviewpage') then
  oid:=(a->>'order')::uuid;o:=private.v2_order_history(null,null,1,oid)->0;
  if o is null then raise exception 'Order unavailable';end if;
  if act='cancelcheck' then return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'cancel')||'?',jsonb_build_array(private.v2_wa_action(l,'cancel','transition',jsonb_build_object('order',oid,'next','cancelled')),private.v2_wa_action(l,'keep','order',jsonb_build_object('order',oid))),'buttons');end if;
  body:=left(o->>'seller_name',100)||E'\n'||private.v2_wa_market_text(l,'status_'||(o->>'status'))||' · ₹'||((o->>'gross_paise')::numeric/100)::text;
  for line in select value from jsonb_array_elements(o->'lines') loop body:=body||E'\n'||left(line->>'crop',35)||' · '||(line->>'quantity_kg')||' kg';end loop;
  opts:='[]';
  if o->'dispute'->>'status' in ('open','responded') then
   body:=body||E'\n'||private.v2_wa_market_text(l,'order_issue');
  end if;
  if role_name='farmer' then next_status:=case o->>'status' when 'pending' then 'accepted' when 'accepted' then 'packed' when 'packed' then 'dispatched' when 'dispatched' then 'arrived' end;
   if next_status is not null then opts:=opts||jsonb_build_array(private.v2_wa_action(l,next_status,'transition',jsonb_build_object('order',oid,'next',next_status)));end if;
  elsif o->>'status'='arrived' and coalesce(o->'dispute'->>'status','resolved')='resolved' then opts:=opts||jsonb_build_array(private.v2_wa_action(l,'received','transition',jsonb_build_object('order',oid,'next','delivered')));
  elsif o->>'status'='delivered' and coalesce(o->'dispute'->>'status','resolved')='resolved' then
   if act='reviewchoose' then
    select value into line from jsonb_array_elements(o->'lines')
    where value->>'id'=a->>'line' and value->>'stars' is null;
    if found then
     for n in 1..5 loop
      opts:=opts||jsonb_build_array(jsonb_build_object('label',n||' ★','act','rating','line',line->'id','order',oid,'stars',n));
     end loop;
     return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'review')||' · '||left(line->>'crop',100),
      opts||jsonb_build_array(private.v2_wa_action(l,'back','order',jsonb_build_object('order',oid))));
    end if;
   end if;
   review_after:=(a->>'review_after')::uuid;
   n:=0;
   for line in
    select value from jsonb_array_elements(o->'lines')
    where value->>'stars' is null and (review_after is null or (value->>'id')::uuid>review_after)
    order by (value->>'id')::uuid limit 6
   loop
    if n=5 then
     opts:=opts||jsonb_build_array(private.v2_wa_action(l,'nextpage','reviewpage',
      jsonb_build_object('order',oid,'review_after',last_review_line)));
     exit;
    end if;
    last_review_line:=(line->>'id')::uuid;
    opts:=opts||jsonb_build_array(jsonb_build_object('label',left(private.v2_wa_phrase(l,'review'),12)||' '||left(line->>'crop',10),
     'act','reviewchoose','order',oid,'line',last_review_line));
    n:=n+1;
   end loop;
   if review_after is not null then
    return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'review'),
     opts||jsonb_build_array(private.v2_wa_action(l,'back','order',jsonb_build_object('order',oid))));
   end if;
  end if;
  if o->>'status' in ('pending','accepted') or (role_name='farmer' and o->>'status'='packed') then opts:=opts||jsonb_build_array(private.v2_wa_action(l,'cancel','cancelcheck',jsonb_build_object('order',oid)));end if;
  return private.v2_wa_reply(u,l,body,opts||jsonb_build_array(private.v2_wa_action(l,'home','menu')));
 end if;
 if act='earnings' then
  x:=private.v2_earnings();
  return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'earnings')
   ||E'\n'||private.v2_wa_market_text(l,'earnings_delivered')||' ₹'||((x->>'delivered_paise')::numeric/100)::text
   ||E'\n'||private.v2_wa_market_text(l,'earnings_pending')||' ₹'||((x->>'pending_paise')::numeric/100)::text,
   jsonb_build_array(private.v2_wa_action(l,'home','menu')));
 end if;
 return private.v2_wa_reply(u,l,'https://agriconnect-q7c2.onrender.com/',jsonb_build_array(private.v2_wa_action(l,'home','menu')));
end $$;

create or replace function private.v2_wa_prepare(p_id text,p_phone text,p_route text,p_command text) returns boolean language plpgsql security definer set search_path='' as $$
declare u uuid; linked timestamptz; role_name text; reply jsonb; old_sub text;old_claims text; chosen_lang text;
begin
 if p_id is null or p_id!~'^[a-f0-9]{64}$' or p_phone is null or p_phone!~'^[1-9][0-9]{6,14}$' or p_command is null or length(p_command)>512 or p_route is null or p_route not in ('link','guide','order','harvest','manager','button','list','publish_photo','publish_photo_help') then raise exception 'Invalid input';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_phone,0));
 if p_route='publish_photo' and not private.v2_wa_publish_photo_permitted(p_id,p_phone) then return false; end if;
 if p_route='publish_photo_help' and not exists(
  select 1 from private.wa_links w join public.profiles p on p.id=w.user_id and p.account_role='farmer'
  join private.v2_wa_state s on s.user_id=w.user_id and s.link_at=w.linked_at
  where w.phone=p_phone and s.step='publish' and s.expires_at>clock_timestamp()
 ) then return false; end if;
 if p_route='link' then return private.wa_relay_prepare(p_id,p_phone,p_route,p_command);end if;
 insert into public.whatsapp_webhook_receipts(message_hash) values(p_id) on conflict do nothing;if not found then return false;end if;
 select w.user_id,w.linked_at,p.account_role into u,linked,role_name from private.wa_links w join public.profiles p on p.id=w.user_id where w.phone=p_phone for share of w;
 if u is null or not coalesce(role_name in ('farmer','customer'),false) then reply:=jsonb_build_object('body','Link a farmer or customer account from your AgriConnect profile.');
 else
  insert into private.v2_wa_state(user_id,link_at,lang) values(u,linked,coalesce((select lang from private.wa_guides where user_id=u),'en')) on conflict(user_id) do update set link_at=excluded.link_at,token=gen_random_uuid(),actions='[]',step='menu',snapshot='{}',expires_at=now() where v2_wa_state.link_at is distinct from excluded.link_at;
  old_sub:=current_setting('request.jwt.claim.sub',true);old_claims:=current_setting('request.jwt.claims',true);
  perform set_config('request.jwt.claim.sub',u::text,true);perform set_config('request.jwt.claims',jsonb_build_object('sub',u,'role','authenticated')::text,true);
  select lang into strict chosen_lang from private.v2_wa_state where user_id=u;
  begin
   if p_route='publish_photo' then
    reply:=private.v2_wa_publish_preview(u,chosen_lang,p_command,p_id);
   elsif p_route='publish_photo_help' then
    reply:=private.v2_wa_publish_prompt(u,chosen_lang,'failed');
   else reply:=private.v2_wa_handle(u,role_name,p_route,p_command); end if;
  exception when raise_exception then
   reply:=private.v2_wa_reply(u,chosen_lang,private.v2_wa_market_text(chosen_lang,'changed'),
    jsonb_build_array(private.v2_wa_action(chosen_lang,'home','menu')));
  end;
  perform set_config('request.jwt.claim.sub',coalesce(old_sub,''),true);perform set_config('request.jwt.claims',coalesce(old_claims,'{}'),true);
 end if;
 insert into private.wa_relay_outbox(message_hash,phone_hash,phone,link_user,link_at,link_role,reply) values(p_id,encode(sha256(convert_to(p_phone,'UTF8')),'hex'),p_phone,u,linked,role_name,reply);
 return true;
end $$;
