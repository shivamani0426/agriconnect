create or replace function private.v2_wa_inventory_text(lang text,key text)
returns text language sql immutable set search_path='' as $$
 select ($labels${
  "title":["My inventory","ನನ್ನ ದಾಸ್ತಾನು","నా స్టాక్","मेरा स्टॉक"],
  "empty":["No produce in your inventory yet.","ನಿಮ್ಮ ದಾಸ್ತಾನಿನಲ್ಲಿ ಇನ್ನೂ ಬೆಳೆ ಇಲ್ಲ.","మీ స్టాక్‌లో ఇంకా పంటలు లేవు.","आपके स्टॉक में अभी उपज नहीं है।"],
  "open":["Choose a listing to view its photo and stock.","ಫೋಟೋ ಮತ್ತು ದಾಸ್ತಾನು ನೋಡಲು ಪಟ್ಟಿಯನ್ನು ಆಯ್ಕೆಮಾಡಿ.","ఫోటో, స్టాక్ చూడటానికి ఒక లిస్టింగ్ ఎంచుకోండి.","फ़ोटो और स्टॉक देखने के लिए एक लिस्टिंग चुनें।"],
  "unavailable":["This listing is unavailable.","ಈ ಪಟ್ಟಿ ಲಭ್ಯವಿಲ್ಲ.","ఈ లిస్టింగ్ అందుబాటులో లేదు.","यह लिस्टिंग उपलब्ध नहीं है।"],
  "stock":["%s kg available · %s kg reserved · %s kg delivered","%s ಕೆಜಿ ಲಭ್ಯ · %s ಕೆಜಿ ಕಾಯ್ದಿರಿಸಲಾಗಿದೆ · %s ಕೆಜಿ ತಲುಪಿಸಲಾಗಿದೆ","%s కిలోలు అందుబాటులో · %s కిలోలు రిజర్వ్ · %s కిలోలు అందించబడ్డాయి","%s किलो उपलब्ध · %s किलो आरक्षित · %s किलो वितरित"],
  "visible":["Visible in marketplace","ಮಾರುಕಟ್ಟೆಯಲ್ಲಿ ಗೋಚರಿಸುತ್ತದೆ","మార్కెట్‌లో కనిపిస్తుంది","बाज़ार में दिखाई देता है"],
  "hidden":["Hidden from marketplace","ಮಾರುಕಟ್ಟೆಯಲ್ಲಿ ಮರೆಮಾಡಲಾಗಿದೆ","మార్కెట్‌లో దాచబడింది","बाज़ार में छिपा है"],
  "sold":["Out of stock","ದಾಸ್ತಾನು ಮುಗಿದಿದೆ","స్టాక్ లేదు","स्टॉक खत्म है"],
  "first":["First page","ಮೊದಲ ಪುಟ","మొదటి పేజీ","पहला पृष्ठ"],
  "manage":["Manage listing","ಪಟ್ಟಿ ನಿರ್ವಹಿಸಿ","లిస్టింగ్ నిర్వహించండి","लिस्टिंग संभालें"],
  "price":["Change price","ಬೆಲೆ ಬದಲಿಸಿ","ధర మార్చండి","कीमत बदलें"],
  "hide":["Hide crop","ಬೆಳೆ ಮರೆಮಾಡಿ","పంటను దాచండి","उपज छिपाएँ"],
  "show":["Show crop","ಬೆಳೆ ತೋರಿಸಿ","పంటను చూపండి","उपज दिखाएँ"],
  "enter_price":["Enter the new price in rupees per kg, for example 42.50.","ಕೆಜಿಗೆ ಹೊಸ ಬೆಲೆಯನ್ನು ರೂಪಾಯಿಗಳಲ್ಲಿ ನಮೂದಿಸಿ. ಉದಾಹರಣೆ 42.50.","కిలోకు కొత్త ధరను రూపాయల్లో పంపండి. ఉదాహరణ 42.50.","प्रति किलो नई कीमत रुपये में लिखें, जैसे 42.50।"],
  "invalid_price":["Enter a positive price with up to two decimal places.","ಎರಡು ದಶಮಾಂಶ ಸ್ಥಾನಗಳವರೆಗಿನ ಧನಾತ್ಮಕ ಬೆಲೆಯನ್ನು ನಮೂದಿಸಿ.","రెండు దశాంశ స్థానాల వరకు సానుకూల ధరను నమోదు చేయండి.","दो दशमलव स्थान तक की धनात्मक कीमत लिखें।"],
  "confirm_price":["Confirm the new price per kg","ಕೆಜಿಗೆ ಹೊಸ ಬೆಲೆಯನ್ನು ದೃಢಪಡಿಸಿ","కిలోకు కొత్త ధరను నిర్ధారించండి","प्रति किलो नई कीमत की पुष्टि करें"],
  "save":["Save price","ಬೆಲೆ ಉಳಿಸಿ","ధర సేవ్ చేయండి","कीमत सहेजें"],
  "cancel_edit":["Cancel","ರದ್ದುಮಾಡಿ","రద్దు చేయండి","रद्द करें"],
  "saved":["Price updated.","ಬೆಲೆ ನವೀಕರಿಸಲಾಗಿದೆ.","ధర నవీకరించబడింది.","कीमत अपडेट हुई।"],
  "hide_done":["Crop hidden.","ಬೆಳೆ ಮರೆಮಾಡಲಾಗಿದೆ.","పంట దాచబడింది.","उपज छिपा दी गई।"],
  "show_done":["Crop set to visible.","ಬೆಳೆಯನ್ನು ಗೋಚರಿಸುವಂತೆ ಹೊಂದಿಸಲಾಗಿದೆ.","పంట కనిపించేలా మార్చబడింది.","उपज दिखाने के लिए सेट है।"],
  "changed":["This listing changed. Review its current settings and try again.","ಈ ಪಟ್ಟಿ ಬದಲಾಗಿದೆ. ಪ್ರಸ್ತುತ ಸೆಟ್ಟಿಂಗ್‌ಗಳನ್ನು ನೋಡಿ ಮತ್ತೆ ಪ್ರಯತ್ನಿಸಿ.","ఈ లిస్టింగ్ మారింది. ప్రస్తుత వివరాలు చూసి మళ్లీ ప్రయత్నించండి.","यह लिस्टिंग बदल गई है। मौजूदा सेटिंग देखकर दोबारा कोशिश करें।"]
 }$labels$::jsonb->key)->>case lang when 'kn' then 1 when 'te' then 2 when 'hi' then 3 else 0 end
$$;

create or replace function private.v2_wa_inventory(u uuid,lang text,act text,action jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare
 row private.v2_lots%rowtype;
 seller uuid;
 cursor_id uuid:=(action->'cursor'->>'id')::uuid;
 cursor_date timestamptz:=(action->'cursor'->>'created_at')::timestamptz;
 last_cursor jsonb;
 opts jsonb:='[]';
 heading text:=private.v2_wa_inventory_text(lang,'title');
 body text;
 details text;
 listing jsonb;
 expected jsonb;
 back_action jsonb;
 notice_key text;
 typed_price numeric;
 new_price integer;
 new_visibility boolean;
 seen integer:=0;
begin
 if u is distinct from auth.uid() or private.account_role() is distinct from 'farmer' then
  raise exception 'Farmer account required';
 end if;
 select id into seller from private.v2_sellers where owner_id=u;
 if act<>'farm' then
  if act='farm_save' then
   select * into row from private.v2_lots where seller_id=seller and id=(action->>'lot')::uuid for update;
  else
   select * into row from private.v2_lots where seller_id=seller and id=(action->>'lot')::uuid;
  end if;
  if not found then
   return private.v2_wa_reply(u,lang,private.v2_wa_inventory_text(lang,'unavailable'),
    jsonb_build_array(jsonb_build_object('label',heading,'act','farm')));
  end if;
  listing:=jsonb_build_object('lot',row.id,'page',action->'page');
  expected:=listing||jsonb_build_object('old_price',row.price_paise_per_kg,'old_published',row.published);
  back_action:=private.v2_wa_action(lang,'back','farm_lot',listing);
  if act in ('farm_price_input','farm_visibility','farm_save') and
   ((action->>'old_price')::integer is distinct from row.price_paise_per_kg
    or (action->>'old_published')::boolean is distinct from row.published) then
   notice_key:='changed';
   act:='farm_lot';
  end if;
  if act='farm_save' then
   new_price:=(action->>'price')::integer;
   new_visibility:=(action->>'published')::boolean;
   perform private.v2_set_listing(row.id,new_price,new_visibility);
   notice_key:=case when new_visibility and not row.published then 'show_done'
                    when not new_visibility and row.published then 'hide_done' else 'saved' end;
   row.price_paise_per_kg:=new_price;
   row.published:=new_visibility;
   act:='farm_lot';
  end if;
  details:=row.crop||E'\n₹'||trim_scale(row.price_paise_per_kg::numeric/100)||'/kg · '||row.grade
   ||E'\n'||format(private.v2_wa_inventory_text(lang,'stock'),trim_scale(row.available_kg),trim_scale(row.reserved_kg),trim_scale(row.delivered_kg))
   ||E'\n'||private.v2_wa_inventory_text(lang,case when not row.published then 'hidden' when row.available_kg=0 then 'sold' else 'visible' end);
  if act='farm_manage' then
   return private.v2_wa_reply(u,lang,details,jsonb_build_array(
    jsonb_build_object('label',private.v2_wa_inventory_text(lang,'price'),'act','farm_price')||listing,
    jsonb_build_object('label',private.v2_wa_inventory_text(lang,case when row.published then 'hide' else 'show' end),
     'act','farm_visibility','published',not row.published)||expected,back_action));
  end if;
  if act='farm_price_input' then
   typed_price:=substring(translate(btrim(action->>'command'),'०१२३४५६७८९౦౧౨౩౪౫౬౭౮౯೦೧೨೩೪೫೬೭೮೯','012345678901234567890123456789')
    from '^₹?[[:blank:]]*([0-9]{1,8}([.][0-9]{1,2})?|[.][0-9]{1,2})$')::numeric*100;
   if typed_price between 1 and 2147483647 then
    return private.v2_wa_reply(u,lang,private.v2_wa_inventory_text(lang,'confirm_price')||E'\n'||row.crop||E'\n₹'
     ||trim_scale(row.price_paise_per_kg::numeric/100)||' → ₹'||trim_scale(typed_price/100),
     jsonb_build_array(jsonb_build_object('label',private.v2_wa_inventory_text(lang,'save'),'act','farm_save',
      'price',typed_price::integer,'published',row.published)||expected,
      jsonb_build_object('label',private.v2_wa_inventory_text(lang,'cancel_edit'),'act','farm_lot')||listing),'buttons');
   end if;
   notice_key:='invalid_price';
   act:='farm_price';
  end if;
  if act='farm_price' then
   body:=coalesce(private.v2_wa_inventory_text(lang,notice_key)||E'\n','')||row.crop||E'\n'
    ||private.v2_wa_inventory_text(lang,'enter_price');
   return private.v2_wa_reply(u,lang,body,jsonb_build_array(back_action),'list',null,'farm_price',expected);
  end if;
  if act='farm_visibility' then
   new_visibility:=(action->>'published')::boolean;
   body:=private.v2_wa_inventory_text(lang,case when new_visibility then 'show' else 'hide' end);
   return private.v2_wa_reply(u,lang,body||'? · '||row.crop,jsonb_build_array(
    jsonb_build_object('label',body,'act','farm_save','price',row.price_paise_per_kg,'published',new_visibility)||expected,
    jsonb_build_object('label',private.v2_wa_inventory_text(lang,'cancel_edit'),'act','farm_lot')||listing),'buttons');
  end if;
  return private.v2_wa_reply(u,lang,coalesce(private.v2_wa_inventory_text(lang,notice_key)||E'\n','')||details,
   jsonb_build_array(jsonb_build_object('label',private.v2_wa_inventory_text(lang,'manage'),'act','farm_manage')||listing,
    jsonb_build_object('label',heading,'act','farm','cursor',action->'page')),
   'buttons',case when row.photo_path~'\.(jpg|png)$' then row.id end);
 end if;
 for row in select * from private.v2_lots
  where seller_id=seller and (cursor_id is null or (created_at,id)<(cursor_date,cursor_id))
  order by created_at desc,id desc limit 5
 loop
  if seen=4 then
   opts:=opts||jsonb_build_array(private.v2_wa_action(lang,'nextpage','farm',jsonb_build_object('cursor',last_cursor)));
   exit;
  end if;
  seen:=seen+1;
  opts:=opts||jsonb_build_array(jsonb_build_object('label',seen||'. '||left(row.crop,14)||' '||to_char(row.harvest_date,'DD Mon'),
   'act','farm_lot','lot',row.id,'page',action->'cursor'));
  last_cursor:=jsonb_build_object('created_at',row.created_at,'id',row.id);
 end loop;
 if cursor_id is not null then
  opts:=opts||jsonb_build_array(jsonb_build_object('label',private.v2_wa_inventory_text(lang,'first'),'act','farm'));
 end if;
 return private.v2_wa_reply(u,lang,heading||E'\n'||private.v2_wa_inventory_text(lang,case when seen=0 then 'empty' else 'open' end),
  opts||jsonb_build_array(private.v2_wa_action(lang,'home','menu')));
end
$$;
create or replace function private.v2_wa_handle(u uuid,role_name text,route text,cmd text) returns jsonb language plpgsql security definer set search_path='' as $$
declare s private.v2_wa_state%rowtype; a jsonb; act text:='menu'; l text; idx integer; t uuid; lot uuid; p record; c jsonb; x jsonb; opts jsonb; body text; after_id uuid; q numeric; price integer; rev bigint; oid uuid; next_status text; o jsonb; line jsonb; n integer; review_after uuid; last_review_line uuid; status_text text; minimum_kg numeric; order_reference text; last_update timestamptz;
 item_count integer; review_page_size integer; items_per_page constant integer:=5;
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
   review_page_size:=case when review_after is null and item_count>items_per_page then 4 else 5 end;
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
