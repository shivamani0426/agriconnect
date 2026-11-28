begin;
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
commit;
