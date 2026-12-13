create function private.v2_wa_timeline_text(lang text,key text)
returns text language sql immutable set search_path='' as $$
 select ($labels${
  "title":["Delivery timeline","ವಿತರಣಾ ಹಂತಗಳು","డెలివరీ దశలు","डिलीवरी की समयरेखा"],
  "current":["Current status","ಪ್ರಸ್ತುತ ಸ್ಥಿತಿ","ప్రస్తుత స్థితి","मौजूदा स्थिति"],
  "next":["Next","ಮುಂದೆ","తర్వాత","आगे"],
  "pending":["Order placed","ಆರ್ಡರ್ ಮಾಡಲಾಗಿದೆ","ఆర్డర్ ఇచ్చారు","ऑर्डर किया गया"],
  "dispatched":["On the way","ದಾರಿಯಲ್ಲಿದೆ","దారిలో ఉంది","रास्ते में"],
  "delivered":["Receipt confirmed","ಸ್ವೀಕೃತಿ ದೃಢಪಟ್ಟಿದೆ","స్వీకరణ నిర్ధారించబడింది","प्राप्ति की पुष्टि"],
  "refunded":["Demo refund recorded.","ಡೆಮೊ ಮರುಪಾವತಿ ದಾಖಲಾಗಿದೆ.","డెమో రీఫండ్ నమోదైంది.","डेमो रिफ़ंड दर्ज हुआ।"],
  "customer_pending":["Waiting for the farmer to accept.","ರೈತರ ಸ್ವೀಕಾರಕ್ಕಾಗಿ ಕಾಯುತ್ತಿದೆ.","రైతు అంగీకారం కోసం వేచి ఉంది.","किसान की स्वीकृति का इंतज़ार है।"],
  "customer_accepted":["The farmer is preparing your produce.","ರೈತರು ನಿಮ್ಮ ಬೆಳೆಯನ್ನು ಸಿದ್ಧಪಡಿಸುತ್ತಿದ್ದಾರೆ.","రైతు మీ పంటను సిద్ధం చేస్తున్నారు.","किसान आपकी उपज तैयार कर रहे हैं।"],
  "customer_packed":["The farmer will dispatch your order next.","ರೈತರು ನಿಮ್ಮ ಆರ್ಡರ್ ಅನ್ನು ರವಾನಿಸುತ್ತಾರೆ.","రైతు మీ ఆర్డర్‌ను పంపుతారు.","किसान आपका ऑर्डर भेजेंगे।"],
  "customer_dispatched":["The farmer will mark the order as arrived.","ರೈತರು ಆರ್ಡರ್ ತಲುಪಿದಾಗ ಗುರುತಿಸುತ್ತಾರೆ.","ఆర్డర్ చేరినప్పుడు రైతు గుర్తిస్తారు.","किसान ऑर्डर पहुँचने पर उसकी पुष्टि करेंगे।"],
  "customer_arrived":["Confirm receipt once you have the produce.","ಬೆಳೆ ಸಿಕ್ಕಾಗ ಸ್ವೀಕೃತಿಯನ್ನು ದೃಢಪಡಿಸಿ.","పంట అందిన తర్వాత స్వీకరణను నిర్ధారించండి.","उपज मिलने पर प्राप्ति की पुष्टि करें।"],
  "farmer_pending":["Accept the order to start preparing it.","ಆರ್ಡರ್ ಸ್ವೀಕರಿಸಿ ಸಿದ್ಧಪಡಿಸಲು ಪ್ರಾರಂಭಿಸಿ.","ఆర్డర్ అంగీకరించి సిద్ధం చేయండి.","ऑर्डर स्वीकार कर तैयारी शुरू करें।"],
  "farmer_accepted":["Mark the order packed when it is ready.","ಸಿದ್ಧವಾದಾಗ ಪ್ಯಾಕ್ ಆಗಿದೆ ಎಂದು ಗುರುತಿಸಿ.","సిద్ధమైన తర్వాత ప్యాక్ అయ్యిందని గుర్తించండి.","तैयार होने पर ऑर्डर को पैक किया हुआ चिह्नित करें।"],
  "farmer_packed":["Mark it dispatched when it leaves the farm.","ಹೊಲದಿಂದ ಹೊರಟಾಗ ರವಾನಿಸಲಾಗಿದೆ ಎಂದು ಗುರುತಿಸಿ.","పొలం నుండి బయలుదేరినప్పుడు పంపినట్లు గుర్తించండి.","खेत से निकलने पर उसे भेजा हुआ चिह्नित करें।"],
  "farmer_dispatched":["Mark it arrived once it reaches the customer.","ಗ್ರಾಹಕರಿಗೆ ತಲುಪಿದಾಗ ಗುರುತಿಸಿ.","కస్టమర్‌కు చేరినప్పుడు గుర్తించండి.","ग्राहक तक पहुँचने पर उसे पहुँचा हुआ चिह्नित करें।"],
  "farmer_arrived":["Waiting for the customer to confirm receipt.","ಗ್ರಾಹಕರು ಸ್ವೀಕೃತಿಯನ್ನು ದೃಢಪಡಿಸಲು ಕಾಯುತ್ತಿದೆ.","కస్టమర్ స్వీకరణ నిర్ధారణ కోసం వేచి ఉంది.","ग्राहक की प्राप्ति पुष्टि का इंतज़ार है।"]
 }$labels$::jsonb->key)->>case lang when 'kn' then 1 when 'te' then 2 when 'hi' then 3 else 0 end
$$;

create function private.v2_wa_delivery_timeline(u uuid,lang text,role_name text,order_info jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare
 oid uuid:=(order_info->>'id')::uuid;
 status text:=order_info->>'status';
 body text;
 next_step text;
 event_row record;
 events jsonb:=order_info->'events';
 options jsonb:=jsonb_build_array(private.v2_wa_action(lang,'back','order',jsonb_build_object('order',oid)));
begin
 body:=private.v2_wa_timeline_text(lang,'title')||' · #'||left(oid::text,8)||E'\n'
  ||private.v2_wa_timeline_text(lang,'current')||' · '
  ||coalesce(private.v2_wa_timeline_text(lang,status),private.v2_wa_market_text(lang,'status_'||status));
 if not (events @> '[{"status":"pending"}]'::jsonb) then
  events:=jsonb_build_array(jsonb_build_object('status','pending','created_at',order_info->'created_at'))||events;
 end if;
 for event_row in
  select stage,event_time from (
   select distinct on (value->>'status') value->>'status' as stage,(value->>'created_at')::timestamptz as event_time,i
   from jsonb_array_elements(events) with ordinality e(value,i)
   where value->>'status' in ('pending','accepted','packed','dispatched','arrived','delivered','cancelled')
    and value->>'created_at' is not null
   order by value->>'status',i desc
  ) recorded order by i
 loop
  body:=body||E'\n'||coalesce(private.v2_wa_timeline_text(lang,event_row.stage),private.v2_wa_market_text(lang,'status_'||event_row.stage))
   ||' · '||to_char(event_row.event_time at time zone 'Asia/Kolkata','DD-MM-YYYY HH24:MI')||' IST';
 end loop;
 if order_info->'dispute'->>'status' in ('open','responded') then
  body:=body||E'\n'||private.v2_wa_market_text(lang,'order_issue');
  options:=options||jsonb_build_array(jsonb_build_object('label',private.v2_wa_issue_text(lang,'title'),'act','issue','order',oid));
 else
  next_step:=private.v2_wa_timeline_text(lang,role_name||'_'||status);
  body:=body||coalesce(E'\n'||private.v2_wa_timeline_text(lang,'next')||' · '||next_step,'');
 end if;
 if status='cancelled' and order_info->>'payment_status'='simulated_refunded' then
  body:=body||E'\n'||private.v2_wa_timeline_text(lang,'refunded');
 end if;
 return private.v2_wa_reply(u,lang,body,options);
end
$$;
revoke all on function private.v2_wa_timeline_text(text,text),private.v2_wa_delivery_timeline(uuid,text,text,jsonb)
 from public,anon,authenticated,service_role;

create or replace function private.v2_wa_handle(u uuid,role_name text,route text,cmd text) returns jsonb language plpgsql security definer set search_path='' as $$
declare s private.v2_wa_state%rowtype; a jsonb; act text:='menu'; l text; idx integer; t uuid; lot uuid; p record; c jsonb; x jsonb; opts jsonb; body text; after_id uuid; q numeric; price integer; rev bigint; oid uuid; next_status text; o jsonb; line jsonb; n integer; review_after uuid; last_review_line uuid; status_text text; minimum_kg numeric; order_reference text; last_update timestamptz;
 item_count integer; review_page_size integer; items_per_page constant integer:=5; issue_available boolean;
 catalogue_page_size constant integer:=3; search_query text; search_grade text; grade_option text; catalogue_context jsonb; catalogue_page jsonb; product_back jsonb;
 search_seller uuid; search_seller_name text; catalogue_exit jsonb;
begin
 select * into s from private.v2_wa_state where user_id=u; l:=s.lang;
 if route in ('list','button') then
  if route='list' and cmd~'^ac_menu:[0-9a-f-]{36}:[1-7]$' then t:=split_part(cmd,':',2)::uuid;idx:=split_part(cmd,':',3)::int;
  elsif route='button' and cmd~'^ac_(confirm|cancel):[0-9a-f-]{36}$' then t:=split_part(cmd,':',2)::uuid;idx:=case when cmd like 'ac_confirm:%' then 1 else 2 end;end if;
  if (route='list' and s.action_mode<>'list') or (route='button' and s.action_mode<>'buttons') or t is distinct from s.token or s.expires_at<=clock_timestamp() or idx is null or idx>jsonb_array_length(s.actions) then
   return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'expired'),jsonb_build_array(private.v2_wa_action(l,'home','menu')));
  end if;
  a:=s.actions->(idx-1);act:=a->>'act';
 elsif role_name='farmer' and route in ('guide','order','harvest','manager')
   and s.step='farm_profile_name' and lower(btrim(cmd)) not in ('hi','hello','menu','help') then
  if s.expires_at<=clock_timestamp() then
   return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'expired'),jsonb_build_array(private.v2_wa_action(l,'home','menu')));
  end if;
  a:=s.snapshot||jsonb_build_object('name',cmd);
  act:='farm_profile_input';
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
 elsif role_name='customer' and route in ('guide','order','harvest','manager')
   and s.step='catalogue_search' and lower(btrim(cmd)) not in ('hi','hello','menu','help') then
  if s.expires_at<=clock_timestamp() then
   return private.v2_wa_reply(u,l,private.v2_wa_phrase(l,'expired'),jsonb_build_array(private.v2_wa_action(l,'home','menu')));
  end if;
  if length(btrim(cmd)) between 1 and 100 then
   a:=(s.snapshot-'after')||jsonb_build_object('query',btrim(cmd));
   act:='browse';
  else
   a:=s.snapshot;
   act:='find_invalid';
  end if;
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
  opts:=case role_name when 'customer' then jsonb_build_array(private.v2_wa_action(l,'browse','browse'),
   jsonb_build_object('label',private.v2_wa_catalogue_text(l,'find'),'act','find_produce'),
   private.v2_wa_action(l,'cart','cart'),private.v2_wa_action(l,'orders','orders'),
   jsonb_build_object('label',private.v2_wa_ranking_text(l,'title'),'act','rankings'),private.v2_wa_action(l,'language','language'))
   else jsonb_build_array(jsonb_build_object('label',private.v2_wa_publish_text(l,'start'),'act','publish_start'),
    private.v2_wa_action(l,'orders','orders'),private.v2_wa_action(l,'earnings','earnings'),
    jsonb_build_object('label',private.v2_wa_inventory_text(l,'title'),'act','farm'),
    jsonb_build_object('label',private.v2_wa_profile_text(l,'profile'),'act','farm_profile'),
    private.v2_wa_action(l,'language','language')) end;
  return private.v2_wa_reply(u,l,'AgriConnect 🌱 · '||private.v2_wa_phrase(l,'demo'),opts);
 end if;
 if role_name='farmer' and act in ('farm','farm_lot','farm_manage','farm_price','farm_price_input','farm_visibility','farm_save') then
  return private.v2_wa_inventory(u,l,act,a);
 end if;
 if act in ('issue','issue_write','issue_input','issue_send','issue_decide','issue_apply') then
  return private.v2_wa_issue(u,l,role_name,act,a);
 end if;
 if role_name='farmer' and act in ('farm_profile','farm_profile_edit','farm_profile_input','farm_profile_save') then
  return private.v2_wa_seller_profile(u,l,act,a);
 end if;
 if role_name='customer' and act='rankings' then
  return private.v2_wa_rankings(u,l,a);
 end if;
 if act='publish_start' and role_name='farmer' then
  if not exists(select 1 from private.v2_sellers where owner_id=u) then
   return private.v2_wa_seller_profile(u,l,'farm_profile_edit','{}'::jsonb);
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
 if role_name='customer' and act in ('browse','find_produce','find_invalid','catalogue_grade') then
  search_query:=nullif(left(btrim(a->>'query'),100),'');
  search_grade:=a->>'grade';
  search_seller:=(a->>'seller')::uuid;
  catalogue_context:=jsonb_build_object('query',search_query,'grade',search_grade,'seller',search_seller,
   'ranking_kind',a->'ranking_kind','ranking_offset',a->'ranking_offset');
  catalogue_page:=catalogue_context||jsonb_build_object('after',a->'after');
  if act in ('find_produce','find_invalid') then
   body:=private.v2_wa_catalogue_text(l,case when act='find_invalid' then 'invalid' else 'prompt' end);
   return private.v2_wa_reply(u,l,body,jsonb_build_array(
    private.v2_wa_action(l,'back','browse',catalogue_page)),'list',null,'catalogue_search',catalogue_page);
  end if;
  if act='catalogue_grade' then
   opts:=jsonb_build_array(jsonb_build_object('label',private.v2_wa_catalogue_text(l,'all'),
    'act','browse')||(catalogue_context-'grade'));
   foreach grade_option in array array['A','B','C'] loop
    opts:=opts||jsonb_build_array(catalogue_context||jsonb_build_object('label',private.v2_wa_catalogue_text(l,'grade')||' '||grade_option,
     'act','browse','grade',grade_option));
   end loop;
   return private.v2_wa_reply(u,l,private.v2_wa_catalogue_text(l,'filter'),opts||jsonb_build_array(
    jsonb_build_object('label',private.v2_wa_phrase(l,'back'),'act','browse','back',true)||catalogue_page));
  end if;
  after_id:=(a->>'after')::uuid;
  opts:='[]';
  n:=0;
  for p in select * from private.v2_search_catalogue(search_query,after_id,catalogue_page_size+1,search_grade,search_seller) loop
   if n=catalogue_page_size then
    opts:=opts||jsonb_build_array(private.v2_wa_action(l,'next','browse',catalogue_context||jsonb_build_object('after',after_id)));
    exit;
   end if;
   n:=n+1;
   after_id:=p.lot_id;
   opts:=opts||jsonb_build_array(jsonb_build_object('label',n||'. '||left(p.crop,9)||' · '||left(p.seller_name,9),
    'act','product','lot',p.lot_id,'catalogue',catalogue_page));
  end loop;
  body:=case when search_query is null then private.v2_wa_phrase(l,'browse')
   else private.v2_wa_catalogue_text(l,'results')||' · '||search_query end;
  catalogue_exit:=private.v2_wa_action(l,'home','menu');
  if search_seller is not null then
   select display_name into search_seller_name from private.v2_sellers where id=search_seller;
   body:=body||coalesce(E'\n'||private.v2_wa_ranking_text(l,'farmer')||' · '||search_seller_name,'');
   catalogue_exit:=jsonb_build_object('label',private.v2_wa_ranking_text(l,'title'),'act','rankings',
    'ranking_kind',a->'ranking_kind','ranking_offset',a->'ranking_offset');
  end if;
  body:=body||coalesce(E'\n'||private.v2_wa_catalogue_text(l,'grade')||' '||search_grade,'');
  if n=0 then body:=body||E'\n'||private.v2_wa_catalogue_text(l,'empty'); end if;
  return private.v2_wa_reply(u,l,body,opts||jsonb_build_array(
   jsonb_build_object('label',private.v2_wa_catalogue_text(l,'find'),'act','find_produce')||catalogue_page,
   jsonb_build_object('label',private.v2_wa_catalogue_text(l,'filter'),'act','catalogue_grade')||catalogue_page,
   catalogue_exit));
 end if;
 if act in ('product','quantity','edit') then
  lot:=(a->>'lot')::uuid;
  select l2.*,s2.display_name into p from private.v2_lots l2 join private.v2_sellers s2 on s2.id=l2.seller_id where l2.id=lot and l2.published and l2.available_kg>0;
  if not found then raise exception 'Listing unavailable';end if;
  c:=private.v2_cart();rev:=(c->>'revision')::bigint;
  if act='product' then
   product_back:=private.v2_wa_action(l,'back','browse',coalesce(a->'catalogue','{}'::jsonb));
   return private.v2_wa_reply(u,l,left(p.crop,100)||E'\n'||left(p.display_name,100)||E'\n₹'||(p.price_paise_per_kg::numeric/100)::text||'/kg · '||p.available_kg||' kg · '||p.grade,
    jsonb_build_array(private.v2_wa_action(l,'qty','quantity',jsonb_build_object('lot',lot)),product_back),'buttons',case when p.photo_path~'\.(jpg|png)$' then lot end);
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
 if act in ('order','orderitems','order_timeline','cancelcheck','reviewchoose','reviewpage') then
  oid:=(a->>'order')::uuid;o:=private.v2_order_history(null,null,1,oid)->0;
  if o is null then raise exception 'Order unavailable';end if;
  if act='order_timeline' then return private.v2_wa_delivery_timeline(u,l,role_name,o); end if;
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
    review_page_size:=review_page_size-1-(item_count>items_per_page)::integer-issue_available::integer;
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
  opts:=opts||jsonb_build_array(jsonb_build_object('label',private.v2_wa_timeline_text(l,'title'),'act','order_timeline','order',oid));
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
