create function private.v2_wa_issue_text(lang text,key text)
returns text language sql immutable set search_path='' as $$
 select ($labels${
  "title":["Order support","ಆರ್ಡರ್ ಸಹಾಯ","ఆర్డర్ సహాయం","ऑर्डर सहायता"],
  "report":["Report an issue","ಸಮಸ್ಯೆ ತಿಳಿಸಿ","సమస్య తెలపండి","समस्या बताएँ"],
  "category":["Choose what went wrong.","ಏನು ಸಮಸ್ಯೆಯಾಯಿತು ಎಂದು ಆಯ್ಕೆಮಾಡಿ.","ఏ సమస్య వచ్చిందో ఎంచుకోండి.","बताएँ कि क्या समस्या हुई।"],
  "not_received":["Order not received","ಆರ್ಡರ್ ಸಿಗಲಿಲ್ಲ","ఆర్డర్ అందలేదు","ऑर्डर नहीं मिला"],
  "wrong_items":["Wrong or missing items","ತಪ್ಪು ಅಥವಾ ಕಾಣದ ವಸ್ತು","తప్పు లేదా లేని వస్తువు","गलत या कम सामान"],
  "quality":["Quality concern","ಗುಣಮಟ್ಟದ ಸಮಸ್ಯೆ","నాణ్యత సమస్య","गुणवत्ता की समस्या"],
  "other":["Other issue","ಬೇರೆ ಸಮಸ್ಯೆ","ఇతర సమస్య","अन्य समस्या"],
  "new":["Describe the issue in 5–500 characters. Leave out contact and payment information.","ಸಮಸ್ಯೆಯನ್ನು 5–500 ಅಕ್ಷರಗಳಲ್ಲಿ ತಿಳಿಸಿ. ಸಂಪರ್ಕ ಮತ್ತು ಪಾವತಿ ಮಾಹಿತಿ ಬೇಡ.","సమస్యను 5–500 అక్షరాల్లో వివరించండి. సంప్రదింపు, చెల్లింపు వివరాలు వద్దు.","समस्या 5–500 अक्षरों में लिखें। संपर्क और भुगतान की जानकारी छोड़ दें।"],
  "response":["Write a response in 5–300 characters. Leave out contact and payment information.","ಉತ್ತರವನ್ನು 5–300 ಅಕ್ಷರಗಳಲ್ಲಿ ಬರೆಯಿರಿ. ಸಂಪರ್ಕ ಮತ್ತು ಪಾವತಿ ಮಾಹಿತಿ ಬೇಡ.","5–300 అక్షరాల్లో జవాబు పంపండి. సంప్రదింపు, చెల్లింపు వివరాలు వద్దు.","5–300 अक्षरों में जवाब लिखें। संपर्क और भुगतान की जानकारी छोड़ दें।"],
  "respond":["Send a response","ಉತ್ತರ ಕಳುಹಿಸಿ","జవాబు పంపండి","जवाब भेजें"],
  "send":["Send","ಕಳುಹಿಸಿ","పంపండి","भेजें"],
  "preview":["Check your message before sending.","ಕಳುಹಿಸುವ ಮೊದಲು ಸಂದೇಶವನ್ನು ಪರಿಶೀಲಿಸಿ.","పంపే ముందు సందేశాన్ని తనిఖీ చేయండి.","भेजने से पहले अपना संदेश जाँचें।"],
  "open":["Waiting for farmer response","ರೈತರ ಉತ್ತರಕ್ಕಾಗಿ ಕಾಯುತ್ತಿದೆ","రైతు జవాబు కోసం వేచి ఉంది","किसान के जवाब का इंतज़ार"],
  "responded":["Waiting for customer decision","ಗ್ರಾಹಕರ ನಿರ್ಧಾರಕ್ಕಾಗಿ ಕಾಯುತ್ತಿದೆ","కస్టమర్ నిర్ణయం కోసం వేచి ఉంది","ग्राहक के फ़ैसले का इंतज़ार"],
  "resolved":["Issue resolved","ಸಮಸ್ಯೆ ಬಗೆಹರಿದಿದೆ","సమస్య పరిష్కరించబడింది","समस्या सुलझ गई"],
  "farmer_response":["Farmer response","ರೈತರ ಉತ್ತರ","రైతు జవాబు","किसान का जवाब"],
  "accept":["Accept resolution","ಪರಿಹಾರ ಒಪ್ಪಿ","పరిష్కారం అంగీకరించండి","समाधान स्वीकारें"],
  "reopen":["Ask for another reply","ಮತ್ತೆ ಉತ್ತರ ಕೇಳಿ","మరో జవాబు అడగండి","दूसरा जवाब माँगें"],
  "confirm":["Confirm","ದೃಢಪಡಿಸಿ","నిర్ధారించండి","पुष्टि करें"],
  "cancel":["Cancel","ರದ್ದುಮಾಡಿ","రద్దు చేయండి","रद्द करें"]
 }$labels$::jsonb->key)->>case lang when 'kn' then 1 when 'te' then 2 when 'hi' then 3 else 0 end
$$;

create function private.v2_wa_issue(u uuid,lang text,role_name text,act text,action jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare
 oid uuid:=(action->>'order')::uuid;
 route_data jsonb:=jsonb_build_object('order',oid);
 order_back jsonb:=private.v2_wa_action(lang,'back','order',route_data);
 issue_back jsonb:=private.v2_wa_action(lang,'back','issue',route_data);
 cancel_action jsonb:=jsonb_build_object('label',private.v2_wa_issue_text(lang,'cancel'),'act','issue')||route_data;
 order_info jsonb;
 dispute jsonb;
 status text;
 can_report boolean;
 kind text:=action->>'kind';
 message text:=btrim(action->>'message');
 category text:=action->>'category';
 body text;
 options jsonb:='[]';
 item text;
begin
 if u is null or u is distinct from auth.uid() or role_name is distinct from private.account_role() then
  raise exception 'Order unavailable';
 end if;
 order_info:=private.v2_order_history(null,null,1,oid)->0;
 if oid is null or order_info is null then raise exception 'Order unavailable'; end if;
 dispute:=order_info->'dispute';
 status:=dispute->>'status';
 can_report:=role_name='customer' and status is null and order_info->>'status' in ('dispatched','arrived','delivered');
 if act in ('issue_write','issue_input','issue_send') then
  if not coalesce((kind='new' and can_report and category in ('not_received','wrong_items','quality','other'))
   or (kind='response' and role_name='farmer' and status='open'),false) then raise exception 'Order issue changed'; end if;
  route_data:=route_data||jsonb_build_object('kind',kind,'category',category);
  if act='issue_send' then
   if kind='new' then perform private.v2_open_order_dispute(oid,category,message);
   else perform private.v2_respond_order_dispute(oid,message); end if;
  elsif act='issue_input' and length(message) between 5 and (case when kind='new' then 500 else 300 end) then
   return private.v2_wa_reply(u,lang,private.v2_wa_issue_text(lang,'preview')||E'\n'||message,
    jsonb_build_array(jsonb_build_object('label',private.v2_wa_issue_text(lang,'send'),'act','issue_send','message',message)||route_data,
     cancel_action),'buttons');
  else
   return private.v2_wa_reply(u,lang,private.v2_wa_issue_text(lang,kind),jsonb_build_array(issue_back),
    'list',null,'order_issue_text',route_data);
  end if;
 elsif act in ('issue_decide','issue_apply') then
  if role_name<>'customer' or status is distinct from 'responded'
   or action->>'response' is distinct from dispute->>'resolution' then raise exception 'Order issue changed'; end if;
  if act='issue_apply' then
   perform private.v2_decide_order_response(oid,(action->>'accept')::boolean,action->>'response');
  else
   body:=private.v2_wa_issue_text(lang,case when (action->>'accept')::boolean then 'accept' else 'reopen' end);
   return private.v2_wa_reply(u,lang,body||'?',jsonb_build_array(
    jsonb_build_object('label',private.v2_wa_issue_text(lang,'confirm'),'act','issue_apply',
     'order',oid,'accept',action->'accept','response',action->'response'),cancel_action),'buttons');
  end if;
 end if;
 if act in ('issue_send','issue_apply') then
  dispute:=(private.v2_order_history(null,null,1,oid)->0)->'dispute';
  status:=dispute->>'status';
 end if;
 if status is null then
  if not can_report then raise exception 'Order unavailable for dispute'; end if;
  foreach item in array array['not_received','wrong_items','quality','other'] loop
   options:=options||jsonb_build_array(jsonb_build_object('label',private.v2_wa_issue_text(lang,item),
    'act','issue_write','kind','new','category',item,'order',oid));
  end loop;
  return private.v2_wa_reply(u,lang,private.v2_wa_issue_text(lang,'category'),options||jsonb_build_array(order_back));
 end if;
 body:=private.v2_wa_issue_text(lang,'title')||' · #'||left(oid::text,8)||E'\n'
  ||private.v2_wa_issue_text(lang,status)||E'\n'||private.v2_wa_issue_text(lang,dispute->>'category')
  ||E'\n'||(dispute->>'details')
  ||coalesce(E'\n'||private.v2_wa_issue_text(lang,'farmer_response')||': '||(dispute->>'resolution'),'');
 if role_name='farmer' and status='open' then
  options:=jsonb_build_array(jsonb_build_object('label',private.v2_wa_issue_text(lang,'respond'),'act','issue_write','kind','response','order',oid));
 elsif role_name='customer' and status='responded' then
  options:=jsonb_build_array(
   jsonb_build_object('label',private.v2_wa_issue_text(lang,'accept'),'act','issue_decide','accept',true,'order',oid,'response',dispute->'resolution'),
   jsonb_build_object('label',private.v2_wa_issue_text(lang,'reopen'),'act','issue_decide','accept',false,'order',oid,'response',dispute->'resolution'));
 end if;
 return private.v2_wa_reply(u,lang,body,options||jsonb_build_array(order_back));
end
$$;
revoke all on function private.v2_wa_issue_text(text,text),private.v2_wa_issue(uuid,text,text,text,jsonb)
 from public,anon,authenticated,service_role;

create or replace function private.v2_wa_handle(u uuid,role_name text,route text,cmd text) returns jsonb language plpgsql security definer set search_path='' as $$
declare s private.v2_wa_state%rowtype; a jsonb; act text:='menu'; l text; idx integer; t uuid; lot uuid; p record; c jsonb; x jsonb; opts jsonb; body text; after_id uuid; q numeric; price integer; rev bigint; oid uuid; next_status text; o jsonb; line jsonb; n integer; review_after uuid; last_review_line uuid; status_text text; minimum_kg numeric; order_reference text; last_update timestamptz;
 item_count integer; review_page_size integer; items_per_page constant integer:=5; issue_available boolean;
begin
 select * into s from private.v2_wa_state where user_id=u; l:=s.lang;
 if route in ('list','button') then
  if route='list' and cmd~'^ac_menu:[0-9a-f-]{36}:[1-7]$' then t:=split_part(cmd,':',2)::uuid;idx:=split_part(cmd,':',3)::int;
  elsif route='button' and cmd~'^ac_(confirm|cancel):[0-9a-f-]{36}$' then t:=split_part(cmd,':',2)::uuid;idx:=case when cmd like 'ac_confirm:%' then 1 else 2 end;end if;
  if (route='list' and s.action_mode<>'list') or (route='button' and s.action_mode<>'buttons') or t is distinct from s.token or s.expires_at<=clock_timestamp() or idx is null or idx>jsonb_array_length(s.actions) then
   return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'expired'),jsonb_build_array(private.v2_wa_action(l,'home','menu')));
  end if;
  a:=s.actions->(idx-1);act:=a->>'act';
 elsif role_name='farmer' and lower(btrim(cmd)) in ('inventory','my inventory') then
  act:='farm';
 elsif role_name='farmer' and lower(cmd)='publish' then
  act:='publish_start';
 elsif role_name='farmer' and route='guide' and s.step='farm_price' and lower(btrim(cmd)) not in ('hi','hello','menu','help') then
  if s.expires_at<=clock_timestamp() then
   return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'expired'),
    jsonb_build_array(jsonb_build_object('label',private.v2_wa_inventory_text(l,'title'),'act','farm')));
  end if;
  a:=s.snapshot||jsonb_build_object('command',cmd);
  act:='farm_price_input';
 elsif role_name='farmer' and s.step='publish' and s.expires_at>clock_timestamp() and lower(cmd) not in ('hi','hello','menu','help') then
  return private.v2_wa_publish_preview(u,l,cmd);
 elsif role_name='customer' and route='guide' and s.step='cart_quantity' and lower(cmd) not in ('hi','hello','menu','help') then
  if s.expires_at<=clock_timestamp() then
   return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'expired'),jsonb_build_array(private.v2_wa_action(l,'home','menu')));
  end if;
  q:=substring(translate(lower(btrim(cmd)),'०१२३४५६७८९౦౧౨౩౪౫౬౭౮౯೦೧೨೩೪೫೬೭೮೯','012345678901234567890123456789')
   from '^([0-9]{1,5}([.][0-9]{1,3})?|[.][0-9]{1,3})([[:blank:]]*kg)?$')::numeric;
  if q is null or q<(s.snapshot->>'min')::numeric or q>(s.snapshot->>'max')::numeric then
   return private.v2_wa_reply(u,l,private.v2_wa_market_text(l,'invalid_quantity')||E'\n'||(s.snapshot->>'prompt'),
    s.actions,'list',null,'cart_quantity',s.snapshot);
  end if;
  a:=s.snapshot||jsonb_build_object('qty',q);
  act:='setqty';
 elsif route in ('guide','order','harvest','manager') and s.step='order_issue_text' and lower(btrim(cmd)) not in ('hi','hello','menu','help') then
  if s.expires_at<=clock_timestamp() then
   return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'expired'),jsonb_build_array(private.v2_wa_action(l,'home','menu')));
  end if;
  a:=s.snapshot||jsonb_build_object('message',cmd);
  act:='issue_input';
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
  opts:=case role_name when 'customer' then jsonb_build_array(private.v2_wa_action(l,'browse','browse'),private.v2_wa_action(l,'cart','cart'),private.v2_wa_action(l,'orders','orders'),private.v2_wa_action(l,'language','language')) else jsonb_build_array(jsonb_build_object('label',private.v2_wa_publish_text(l,'start'),'act','publish_start'),private.v2_wa_action(l,'orders','orders'),private.v2_wa_action(l,'earnings','earnings'),jsonb_build_object('label',private.v2_wa_inventory_text(l,'title'),'act','farm'),private.v2_wa_action(l,'language','language')) end;
  return private.v2_wa_reply(u,l,'AgriConnect 🌱 · '||private.v2_wa_phrase(l,'demo'),opts);
 end if;
 if role_name='farmer' and act in ('farm','farm_lot','farm_manage','farm_price','farm_price_input','farm_visibility','farm_save') then
  return private.v2_wa_inventory(u,l,act,a);
 end if;
 if act in ('issue','issue_write','issue_input','issue_send','issue_decide','issue_apply') then
  return private.v2_wa_issue(u,l,role_name,act,a);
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
   jsonb_build_array(jsonb_build_object('label',private.v2_wa_inventory_text(l,'title'),'act','farm'),private.v2_wa_action(l,'home','menu')));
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
  opts:=opts||jsonb_build_array(private.v2_wa_action(l,'back','cart'));
  body:=private.v2_wa_phrase(l,'qty')||' · '||p.crop||E'\n'||p.display_name||E'\n₹'||(p.price_paise_per_kg::numeric/100)::text||'/kg';
  -- A priced cart line must round to at least one paise.
  minimum_kg:=ceil(500.0/p.price_paise_per_kg)/1000;
  if minimum_kg>p.available_kg then
   return private.v2_wa_reply(u,l,body||E'\n'||private.v2_wa_market_text(l,'quantity_unavailable'),opts);
  end if;
  body:=body||E'\n'||private.v2_wa_market_text(l,'type_quantity')||E'\n'
   ||private.v2_wa_market_text(l,'quantity_range')||' · '||trim_scale(minimum_kg)||'–'||trim_scale(p.available_kg)||' kg';
  return private.v2_wa_reply(u,l,body,opts,'list',null,'cart_quantity',
   jsonb_build_object('lot',lot,'price',p.price_paise_per_kg,'revision',rev,'min',minimum_kg,'max',p.available_kg,'prompt',body));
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
  select id into lot from private.v2_lots where id=(x->>'lot_id')::uuid and published and available_kg>0 and photo_path~'\.(jpg|png)$';
  return private.v2_wa_reply(u,l,(x->>'crop')||' · '||(x->>'seller_name')||E'\n'||trim_scale((x->>'quantity_kg')::numeric)||' kg',
   jsonb_build_array(private.v2_wa_action(l,'qty','edit',jsonb_build_object('lot',x->'lot_id')),
    private.v2_wa_action(l,'remove','remove',jsonb_build_object('lot',x->'lot_id','price',x->'current_price','revision',c->'revision'))),
   'buttons',lot);
 end if;
 if act='address' then c:=private.v2_cart();if jsonb_array_length(c->'lines')=0 then raise exception 'Empty cart';end if;return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'address'),jsonb_build_array(private.v2_wa_action(l,'back','cart')),'buttons',null,'address',jsonb_build_object('revision',c->'revision'));end if;
 if act='confirm' then perform private.v2_checkout((a->>'request')::uuid,(a->>'revision')::bigint,a->>'address');act:='orders';end if;
 if act='transition' then perform private.v2_transition((a->>'order')::uuid,a->>'next');act:='orders';end if;
 if act='rating' then
  perform private.v2_review((a->>'line')::uuid,(a->>'stars')::int);
  act:=case when a->>'review_after' is not null then 'reviewpage' when a ? 'order' then 'order' else 'orders' end;
 end if;
 if act='orders' then
  c:=private.v2_order_history((a->>'before')::timestamptz,(a->>'after')::uuid,6,null);
  opts:='[]';body:=private.v2_wa_phrase(l,'orders');
  for x in select value from jsonb_array_elements(c) with ordinality page(value,i) where i<=5 order by i loop
   status_text:=private.v2_wa_market_text(l,'status_'||(x->>'status'));
   order_reference:='#'||left(x->>'id',8);
   body:=body||E'\n'||order_reference||' · '||status_text||' · ₹'||to_char((x->>'gross_paise')::numeric/100,'FM99999999999999990.00');
   opts:=opts||jsonb_build_array(jsonb_build_object('label',left(x->>'seller_name',12)||' · '||order_reference,'act','order','order',x->'id'));
  end loop;
  if jsonb_array_length(c)>5 then
   opts:=opts||jsonb_build_array(private.v2_wa_action(l,'nextpage','orders',
    jsonb_build_object('before',c->4->'created_at','after',c->4->'id')));
  end if;
  if jsonb_array_length(c)=0 then
   body:=body||E'\n'||private.v2_wa_market_text(l,'empty_orders');
  end if;
  return private.v2_wa_reply(u,l,body,opts||jsonb_build_array(private.v2_wa_action(l,'home','menu')));
 end if;
 if act in ('order','orderitems','cancelcheck','reviewchoose','reviewpage') then
  oid:=(a->>'order')::uuid;o:=private.v2_order_history(null,null,1,oid)->0;
  if o is null then raise exception 'Order unavailable';end if;
  item_count:=jsonb_array_length(o->'lines');
  issue_available:=o->'dispute'->>'status' is not null or
   (role_name='customer' and o->>'status' in ('dispatched','arrived','delivered'));
  if act='orderitems' then
   idx:=least(greatest(0,coalesce((a->>'offset')::int,0)),
    greatest(0,((item_count-1)/items_per_page)*items_per_page));
   body:=private.v2_wa_market_text(l,'order_items')||' · #'||left(oid::text,8);
   for line in select value from jsonb_array_elements(o->'lines') with ordinality items(value,i)
    order by i offset idx limit items_per_page
   loop
    body:=body||E'\n'||left(line->>'crop',100)||' · '||trim_scale((line->>'quantity_kg')::numeric)||' kg · ₹'
     ||to_char((line->>'gross_paise')::numeric/100,'FM99999999999999990.00');
   end loop;
   opts:='[]';
   if idx>0 then
    opts:=opts||jsonb_build_array(jsonb_build_object('label',private.v2_wa_market_text(l,'previous_page'),
     'act','orderitems','order',oid,'offset',idx-items_per_page));
   end if;
   if idx+items_per_page<item_count then
    opts:=opts||jsonb_build_array(private.v2_wa_action(l,'nextpage','orderitems',
     jsonb_build_object('order',oid,'offset',idx+items_per_page)));
   end if;
   return private.v2_wa_reply(u,l,body,opts||jsonb_build_array(
    private.v2_wa_action(l,'back','order',jsonb_build_object('order',oid))));
  end if;
  if act='cancelcheck' then return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'cancel')||'?',jsonb_build_array(private.v2_wa_action(l,'cancel','transition',jsonb_build_object('order',oid,'next','cancelled')),private.v2_wa_action(l,'keep','order',jsonb_build_object('order',oid))),'buttons');end if;
  body:=left(o->>'seller_name',100)||E'\n'||private.v2_wa_market_text(l,'status_'||(o->>'status'))
   ||' · ₹'||to_char((o->>'gross_paise')::numeric/100,'FM99999999999999990.00')||E'\n#'||left(oid::text,8);
  last_update:=(o->'events'->(-1)->>'created_at')::timestamptz;
  if last_update is not null then
   body:=body||E'\n'||private.v2_wa_market_text(l,'last_update')||' · '
    ||to_char(last_update at time zone 'Asia/Kolkata','DD-MM-YYYY HH24:MI')||' IST';
  end if;
  opts:='[]';
  if o->'dispute'->>'status' in ('open','responded') then
   body:=body||E'\n'||private.v2_wa_market_text(l,'order_issue');
  end if;
  for line in select value from jsonb_array_elements(o->'lines') with ordinality items(value,i) where i<=5 order by i loop
   body:=body||E'\n'||left(line->>'crop',35)||' · '||(line->>'quantity_kg')||' kg';
  end loop;
  if role_name='farmer' then next_status:=case o->>'status' when 'pending' then 'accepted' when 'accepted' then 'packed' when 'packed' then 'dispatched' when 'dispatched' then 'arrived' end;
   if next_status is not null then opts:=opts||jsonb_build_array(private.v2_wa_action(l,next_status,'transition',jsonb_build_object('order',oid,'next',next_status)));end if;
  elsif o->>'status'='arrived' and coalesce(o->'dispute'->>'status','resolved')='resolved' then opts:=opts||jsonb_build_array(private.v2_wa_action(l,'received','transition',jsonb_build_object('order',oid,'next','delivered')));
  elsif o->>'status'='delivered' and coalesce(o->'dispute'->>'status','resolved')='resolved' then
   if act='reviewchoose' then
    select value into line from jsonb_array_elements(o->'lines')
    where value->>'id'=a->>'line' and value->>'stars' is null;
    if found then
     for n in 1..5 loop
       opts:=opts||jsonb_build_array(jsonb_build_object('label',n||' ★','act','rating','line',line->'id','order',oid,'stars',n,
        'review_after',a->'review_after'));
     end loop;
     return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'review')||' · '||left(line->>'crop',100),
      opts||jsonb_build_array(private.v2_wa_action(l,'back',
       case when a->>'review_after' is null then 'order' else 'reviewpage' end,
       jsonb_build_object('order',oid,'review_after',a->'review_after'))));
    end if;
   end if;
   review_after:=(a->>'review_after')::uuid;
   review_page_size:=5;
   if review_after is null then
    review_page_size:=review_page_size-(item_count>items_per_page)::integer-issue_available::integer;
   end if;
   n:=0;
   for line in
    select value from jsonb_array_elements(o->'lines')
    where value->>'stars' is null and (review_after is null or (value->>'id')::uuid>review_after)
    order by (value->>'id')::uuid limit review_page_size+1
   loop
    if n=review_page_size then
     opts:=opts||jsonb_build_array(private.v2_wa_action(l,'nextpage','reviewpage',
      jsonb_build_object('order',oid,'review_after',last_review_line)));
     exit;
    end if;
    last_review_line:=(line->>'id')::uuid;
    opts:=opts||jsonb_build_array(jsonb_build_object('label',left(private.v2_wa_phrase(l,'review'),12)||' '||left(line->>'crop',10),
     'act','reviewchoose','order',oid,'line',last_review_line,'review_after',review_after));
    n:=n+1;
   end loop;
   if review_after is not null then
    return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'review'),
     opts||jsonb_build_array(private.v2_wa_action(l,'back','order',jsonb_build_object('order',oid))));
   end if;
  end if;
  if o->>'status' in ('pending','accepted') or (role_name='farmer' and o->>'status'='packed') then opts:=opts||jsonb_build_array(private.v2_wa_action(l,'cancel','cancelcheck',jsonb_build_object('order',oid)));end if;
  if item_count>items_per_page then
   opts:=opts||jsonb_build_array(jsonb_build_object('label',private.v2_wa_market_text(l,'order_items'),
    'act','orderitems','order',oid));
  end if;
  if issue_available then
   opts:=opts||jsonb_build_array(jsonb_build_object('label',private.v2_wa_issue_text(l,
    case when o->'dispute'->>'status' is null then 'report' else 'title' end),'act','issue','order',oid));
  end if;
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
