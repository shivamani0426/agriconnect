-- Temporary photo claims are private and are usable only by the exact linked
-- farmer conversation that requested them. Storage is managed through its API.
create table private.v2_wa_publish_photos (
 message_hash text primary key check (message_hash ~ '^[a-f0-9]{64}$'),
 user_id uuid references public.profiles(id) on delete set null,
 link_at timestamptz not null,
 draft_token uuid not null,
 path text not null unique,
 details jsonb not null,
 expires_at timestamptz not null default (clock_timestamp()+interval '30 minutes'),
 unique(user_id,draft_token)
);
create index v2_wa_publish_photos_expiry on private.v2_wa_publish_photos(expires_at);
alter table private.v2_wa_publish_photos enable row level security;
revoke all on private.v2_wa_publish_photos from public,anon,authenticated,service_role;

create function private.v2_wa_publish_text(lang text,key text)
returns text language sql immutable set search_path='' as $$
 select (case lang
 when 'kn' then '{"start":"ಬೆಳೆ ಪ್ರಕಟಿಸಿ","prompt":"ಬೆಳೆ | ಕೆಜಿ | ₹/ಕೆಜಿ | ಗ್ರೇಡ್ (A/B/C) | ಕಟಾವು ದಿನಾಂಕ (YYYY-MM-DD) ಕಳುಹಿಸಿ. ಉದಾ: Tomato | 5 | 30 | A |","photo":"ಈ ವಿವರಗಳನ್ನು ಫೋಟೋದ ಶೀರ್ಷಿಕೆಯಲ್ಲೂ ಕಳುಹಿಸಬಹುದು.","invalid":"ವಿವರಗಳನ್ನು ಪರಿಶೀಲಿಸಿ ಮತ್ತೆ ಕಳುಹಿಸಿ.","preview":"ನಿಮ್ಮ ಬೆಳೆ ವಿವರಗಳನ್ನು ಪರಿಶೀಲಿಸಿ. ಪ್ರಕಟಿಸುವ ಮೂಲಕ ಈ ಬೆಳೆ ನಿಮ್ಮದು ಎಂದು ದೃಢಪಡಿಸಿ.","done":"ಬೆಳೆ ಮಾರುಕಟ್ಟೆಯಲ್ಲಿ ಪ್ರಕಟಿಸಲಾಗಿದೆ.","seller":"ಮೊದಲು ವೆಬ್‌ನಲ್ಲಿ ನಿಮ್ಮ ರೈತ ಪ್ರೊಫೈಲ್ ರಚಿಸಿ.","failed":"ಫೋಟೋ ಸೇರಿಸಲಾಗಲಿಲ್ಲ. ಮತ್ತೆ ಪ್ರಯತ್ನಿಸಿ ಅಥವಾ ಫೋಟೋ ಇಲ್ಲದೆ ವಿವರಗಳನ್ನು ಕಳುಹಿಸಿ.","with_photo":"ಫೋಟೋ ಸೇರಿಸಲಾಗಿದೆ."}'::jsonb
 when 'te' then '{"start":"పంటను ప్రచురించండి","prompt":"పంట | కిలోలు | ₹/కిలో | గ్రేడ్ (A/B/C) | కోత తేదీ (YYYY-MM-DD) పంపండి. ఉదా: Tomato | 5 | 30 | A |","photo":"ఈ వివరాలను ఫోటో శీర్షికలో కూడా పంపవచ్చు.","invalid":"వివరాలను సరిచూసి మళ్లీ పంపండి.","preview":"వివరాలను తనిఖీ చేయండి. ప్రచురించడం ద్వారా పంట మీది అని నిర్ధారించండి.","done":"పంట మార్కెట్‌లో ప్రచురించబడింది.","seller":"ముందుగా వెబ్‌లో మీ రైతు ప్రొఫైల్ సృష్టించండి.","failed":"ఫోటో జోడించలేకపోయాం. మళ్లీ ప్రయత్నించండి లేదా ఫోటో లేకుండా వివరాలు పంపండి.","with_photo":"ఫోటో జోడించబడింది."}'::jsonb
 when 'hi' then '{"start":"उपज प्रकाशित करें","prompt":"फसल | किलो | ₹/किलो | ग्रेड (A/B/C) | कटाई की तारीख (YYYY-MM-DD) भेजें। उदाहरण: Tomato | 5 | 30 | A |","photo":"ये विवरण फ़ोटो के कैप्शन में भी भेज सकते हैं।","invalid":"विवरण जाँचकर फिर से भेजें।","preview":"विवरण जाँचें। प्रकाशित करके पुष्टि करें कि उपज आपकी है।","done":"उपज बाज़ार में प्रकाशित हो गई।","seller":"पहले वेबसाइट पर किसान प्रोफ़ाइल बनाएँ।","failed":"फ़ोटो नहीं जुड़ी। फिर कोशिश करें या बिना फ़ोटो विवरण भेजें।","with_photo":"फ़ोटो जुड़ गई है।"}'::jsonb
 else '{"start":"Publish produce","prompt":"Send crop | kg | ₹/kg | grade (A/B/C) | harvest date (YYYY-MM-DD). Example: Tomato | 5 | 30 | A |","photo":"You can send these details as the caption of a produce photo.","invalid":"Check the produce details and try again.","preview":"Check the details. By publishing, you confirm this is your own produce.","done":"Produce published to the marketplace.","seller":"Create your farmer profile on the website first.","failed":"The photo could not be attached. Try again or send the details without a photo.","with_photo":"Photo attached."}'::jsonb
 end)->>key
$$;

create function private.v2_wa_produce_details(caption text)
returns jsonb language plpgsql stable set search_path='' as $$
declare parts text[]; harvest date; kg numeric; paise integer;
begin
 parts:=regexp_split_to_array(btrim(caption),'[[:blank:]]*[|][[:blank:]]*');
 if array_length(parts,1) is distinct from 5
    or parts[1] !~ '^[^[:cntrl:]]{1,100}$'
    or parts[2] !~ '^[0-9]{1,5}([.][0-9]{1,3})?$'
    or parts[3] !~ '^[0-9]{1,8}([.][0-9]{1,2})?$'
    or upper(parts[4]) not in ('A','B','C')
    or parts[5] !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return null; end if;
 kg:=parts[2]::numeric;
 if kg not between 0.001 and 10000 or parts[3]::numeric not between 0.01 and 21474836.47 then return null; end if;
 paise:=(parts[3]::numeric*100)::integer;
 begin harvest:=parts[5]::date; exception when datetime_field_overflow or invalid_datetime_format then return null; end;
 if harvest>current_date then return null; end if;
 return jsonb_build_object('crop',parts[1],'grade',upper(parts[4]),'date',harvest,'kg',kg,'price',paise);
end
$$;

create function private.v2_wa_publish_prompt(u uuid,lang text,problem text default null)
returns jsonb language sql set search_path='' as $$
 select private.v2_wa_reply(u,lang,
  coalesce(private.v2_wa_publish_text(lang,problem)||E'\n','')||
  private.v2_wa_publish_text(lang,'prompt')||' '||current_date::text||E'\n'||private.v2_wa_publish_text(lang,'photo'),
  jsonb_build_array(private.v2_wa_action(lang,'home','menu')),'list',null,'publish')
$$;

create function private.v2_wa_publish_preview(u uuid,lang text,cmd text,photo_message text default null)
returns jsonb language plpgsql set search_path='' as $$
declare
 draft jsonb;
 photo private.v2_wa_publish_photos%rowtype;
begin
 if u is distinct from auth.uid() or private.account_role() is distinct from 'farmer' then
  raise exception 'Farmer account required';
 end if;
 if photo_message is null then draft:=private.v2_wa_produce_details(cmd);
 else
  select j.* into photo from private.v2_wa_publish_photos j join private.v2_wa_state s on s.user_id=j.user_id
  where j.message_hash=photo_message and j.user_id=u and s.step='publish' and s.token=j.draft_token
    and s.link_at=j.link_at and s.expires_at>clock_timestamp()
    and j.expires_at>clock_timestamp()+interval '11 minutes'
    and exists(select 1 from storage.objects where bucket_id='v2-produce-photos' and name=j.path);
  if not found then raise exception 'Photo draft unavailable'; end if;
  draft:=photo.details||jsonb_build_object('photo',photo.path,'photo_message',photo.message_hash);
 end if;
 if draft is null then return private.v2_wa_publish_prompt(u,lang,'invalid'); end if;
 return private.v2_wa_reply(u,lang,private.v2_wa_publish_text(lang,'preview')||E'\n'||
  (draft->>'crop')||' · '||(draft->>'kg')||' kg · ₹'||((draft->>'price')::numeric/100)::text||'/kg · '||
  (draft->>'grade')||' · '||(draft->>'date')||
  case when photo_message is null then '' else E'\n'||private.v2_wa_publish_text(lang,'with_photo') end,
  jsonb_build_array(
   jsonb_build_object('label',private.v2_wa_publish_text(lang,'start'),'act','publish_confirm','request',gen_random_uuid())||draft,
   private.v2_wa_action(lang,'back','publish_start')),'buttons');
end;
$$;

create function private.v2_wa_claim_publish_photo(p_id text,p_phone text,p_ext text,p_caption text)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 target record;
 details jsonb;
 path text;
begin
 if p_id is null or p_id!~'^[a-f0-9]{64}$' or p_phone is null or p_phone!~'^[1-9][0-9]{6,14}$'
    or p_ext is null or p_ext not in ('jpg','png','webp') or coalesce(length(p_caption),513)>512 then
  return jsonb_build_object('state','invalid');
 end if;
 perform pg_advisory_xact_lock(hashtextextended(p_phone,0));
 if exists(select 1 from public.whatsapp_webhook_receipts where message_hash=p_id) then
  return jsonb_build_object('state','duplicate');
 end if;
 select w.user_id,w.linked_at,s.token,f.id as seller_id into target from private.wa_links w
 join public.profiles p on p.id=w.user_id and p.account_role='farmer'
 join private.v2_sellers f on f.owner_id=w.user_id
 join private.v2_wa_state s on s.user_id=w.user_id and s.link_at=w.linked_at
 where w.phone=p_phone and s.step='publish' and s.expires_at>clock_timestamp()
 for share of w;
 if not found then return jsonb_build_object('state','unavailable'); end if;
 details:=private.v2_wa_produce_details(p_caption);
 if details is null then return jsonb_build_object('state','invalid'); end if;
 path:=target.seller_id::text||'/'||gen_random_uuid()::text||'.'||p_ext;
 insert into private.v2_wa_publish_photos(message_hash,user_id,link_at,draft_token,path,details)
 values(p_id,target.user_id,target.linked_at,target.token,path,details) on conflict do nothing;
 if not found then return jsonb_build_object('state','busy'); end if;
 return jsonb_build_object('state','claimed','path',path);
end;
$$;

create function private.v2_wa_publish_photo_permitted(p_id text,p_phone text)
returns boolean language sql volatile security definer set search_path='' as $$
 select exists(
  select 1 from private.v2_wa_publish_photos j
  join private.wa_links w on w.user_id=j.user_id and w.linked_at=j.link_at
  join public.profiles p on p.id=w.user_id and p.account_role='farmer'
  join private.v2_wa_state s on s.user_id=w.user_id and s.token=j.draft_token and s.link_at=j.link_at
  where j.message_hash=p_id and w.phone=p_phone and s.step='publish' and s.expires_at>clock_timestamp()
    and j.expires_at>clock_timestamp()+interval '11 minutes'
 )
$$;

create function private.v2_wa_expired_publish_photos()
returns text[] language sql volatile security definer set search_path='' as $$
 select coalesce(array_agg(path),'{}')
 from (select j.path from private.v2_wa_publish_photos j where j.expires_at<=clock_timestamp()
  and not exists(select 1 from private.v2_lots l where l.photo_path=j.path)
  order by j.expires_at limit 20) expired
$$;

create function private.v2_wa_forget_publish_photo(p_path text)
returns void language sql security definer set search_path='' as $$
 delete from private.v2_wa_publish_photos j where j.path=p_path and j.expires_at<=clock_timestamp()
  and not exists(select 1 from storage.objects o where o.bucket_id='v2-produce-photos' and o.name=j.path)
$$;

create function public.v2_wa_claim_publish_photo(p_id text,p_phone text,p_ext text,p_caption text)
returns jsonb language sql security invoker set search_path='' as $$
 select private.v2_wa_claim_publish_photo(p_id,p_phone,p_ext,p_caption)
$$;
create function public.v2_wa_publish_photo_permitted(p_id text,p_phone text)
returns boolean language sql security invoker set search_path='' as $$
 select private.v2_wa_publish_photo_permitted(p_id,p_phone)
$$;
create function public.v2_wa_expired_publish_photos()
returns text[] language sql security invoker set search_path='' as $$
 select private.v2_wa_expired_publish_photos()
$$;
create function public.v2_wa_forget_publish_photo(p_path text)
returns void language sql security invoker set search_path='' as $$
 select private.v2_wa_forget_publish_photo(p_path)
$$;

revoke all on function private.v2_wa_publish_text(text,text),private.v2_wa_produce_details(text),
 private.v2_wa_publish_prompt(uuid,text,text),private.v2_wa_publish_preview(uuid,text,text,text),
 private.v2_wa_claim_publish_photo(text,text,text,text),public.v2_wa_claim_publish_photo(text,text,text,text),
 private.v2_wa_publish_photo_permitted(text,text),public.v2_wa_publish_photo_permitted(text,text),
 private.v2_wa_expired_publish_photos(),public.v2_wa_expired_publish_photos(),
 private.v2_wa_forget_publish_photo(text),public.v2_wa_forget_publish_photo(text)
from public,anon,authenticated,service_role;
grant execute on function private.v2_wa_claim_publish_photo(text,text,text,text),public.v2_wa_claim_publish_photo(text,text,text,text),
 private.v2_wa_publish_photo_permitted(text,text),public.v2_wa_publish_photo_permitted(text,text),
 private.v2_wa_expired_publish_photos(),public.v2_wa_expired_publish_photos(),
 private.v2_wa_forget_publish_photo(text),public.v2_wa_forget_publish_photo(text)
to service_role;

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

create or replace function private.v2_wa_prepare(p_id text,p_phone text,p_route text,p_command text) returns boolean language plpgsql security definer set search_path='' as $$
declare u uuid; linked timestamptz; role_name text; reply jsonb; old_sub text;old_claims text;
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
  begin
   if p_route='publish_photo' then
    reply:=private.v2_wa_publish_preview(u,(select lang from private.v2_wa_state where user_id=u),p_command,p_id);
   elsif p_route='publish_photo_help' then
    reply:=private.v2_wa_publish_prompt(u,(select lang from private.v2_wa_state where user_id=u),'failed');
   else reply:=private.v2_wa_handle(u,role_name,p_route,p_command); end if;
  exception when raise_exception then reply:=private.v2_wa_reply(u,(select lang from private.v2_wa_state where user_id=u),'Stock, price or order changed. Refresh and choose again.',jsonb_build_array(jsonb_build_object('label','Main menu','act','menu')));end;
  perform set_config('request.jwt.claim.sub',coalesce(old_sub,''),true);perform set_config('request.jwt.claims',coalesce(old_claims,'{}'),true);
 end if;
 insert into private.wa_relay_outbox(message_hash,phone_hash,phone,link_user,link_at,link_role,reply) values(p_id,encode(sha256(convert_to(p_phone,'UTF8')),'hex'),p_phone,u,linked,role_name,reply);
 return true;
end $$;

notify pgrst, 'reload schema';
