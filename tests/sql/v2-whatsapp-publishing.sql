-- Included in the 2.0 cutover rehearsal transaction.
insert into private.wa_links(user_id,phone) values
 ('08110000-0000-4000-8000-000000000002','919000081102');

create function pg_temp.wa_publish_message(phone text,route text,command text)
returns jsonb language plpgsql as $$
declare
 message_id text:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
 reply jsonb;
begin
 assert public.v2_wa_prepare(message_id,phone,route,command);
 assert not public.v2_wa_prepare(message_id,phone,route,command),'Duplicate message should not mutate stock';
 select o.reply into strict reply from private.wa_relay_outbox o where o.message_hash=message_id;
 return reply;
end;
$$;

create function pg_temp.wa_publish_menu(phone text,action text,field text default null,expected text default null)
returns jsonb language plpgsql as $$
declare
 token uuid;
 action_index bigint;
begin
 select s.token,i into strict token,action_index
 from private.wa_links l join private.v2_wa_state s on s.user_id=l.user_id
 cross join lateral jsonb_array_elements(s.actions) with ordinality actions(a,i)
 where l.phone=wa_publish_menu.phone and a->>'act'=action
  and (field is null or a->>field=expected);
 return pg_temp.wa_publish_message(phone,'list','ac_menu:'||token||':'||action_index);
end;
$$;

do $$
declare
 farmer constant text:='919000081102';
 buyer constant text:='919000081100';
 india_today constant date:=(now() at time zone 'Asia/Kolkata')::date;
 original_timezone constant text:=current_setting('TimeZone');
 caption text:='Turnips | 2.5 | 35.50 | B | '||india_today;
 photo_id constant text:=repeat('1',64);
 abandoned_id constant text:=repeat('2',64);
 draft jsonb;
 claim jsonb;
 abandoned jsonb;
 confirm_id text;
 successes integer;
 photo_lot uuid;
begin
 perform set_config('TimeZone',case when (now() at time zone 'Etc/GMT+12')::date<>india_today
  then 'Etc/GMT+12' else 'Pacific/Kiritimati' end,true);
 assert current_date<>india_today;
 assert not has_function_privilege('authenticated','public.v2_wa_claim_publish_photo(text,text,text,text)','EXECUTE');
 assert has_function_privilege('service_role','public.v2_wa_claim_publish_photo(text,text,text,text)','EXECUTE');
 assert has_function_privilege('service_role','public.v2_wa_draft_photo(text,text)','EXECUTE');
 assert not has_function_privilege('authenticated','public.v2_wa_draft_photo(text,text)','EXECUTE');
 assert not has_table_privilege('authenticated','private.v2_wa_publish_photos','SELECT');
 assert private.v2_wa_produce_details('Parsnip | 1 | 2 | A | 2026-02-30') is null;
 assert private.v2_wa_produce_details('Parsnip | 1 | 2 | A | '||(india_today+1)) is null;
 assert private.v2_wa_produce_details('Parsnip | 1 | 21474836.48 | A | '||india_today) is null;

 perform pg_temp.wa_publish_message(buyer,'guide','HI');
 assert public.v2_wa_claim_publish_photo(photo_id,buyer,'png',caption)->>'state'='unavailable';
 assert not exists(select 1 from private.v2_lots where crop='Turnips');

 perform pg_temp.wa_publish_message(farmer,'guide','HI');
 assert pg_temp.wa_publish_menu(farmer,'publish_start')->>'body' like ('Send crop%'||india_today||'%');
 draft:=pg_temp.wa_publish_message(farmer,'guide','Bok choy | 1 | 25 | A | '||india_today);
 confirm_id:=draft->'buttons'->0->>'id';
 assert confirm_id is not null and not exists(select 1 from private.v2_lots where crop='Bok choy');
 perform pg_temp.wa_publish_message(farmer,'guide',confirm_id);
 perform pg_temp.wa_publish_message(farmer,'button',confirm_id);
 assert not exists(select 1 from private.v2_lots where crop='Bok choy'),'Stale or typed confirmation published stock';

 perform pg_temp.wa_publish_message(farmer,'guide','publish');
 draft:=pg_temp.wa_publish_message(farmer,'guide','Bok choy | 1 | 25 | A | '||india_today);
 confirm_id:=draft->'buttons'->0->>'id';
 assert pg_temp.wa_publish_message(farmer,'button',confirm_id)->>'body' like 'Produce published%';
 perform pg_temp.wa_publish_message(farmer,'button',confirm_id);
 select count(*) into successes from private.v2_lots where crop='Bok choy' and photo_path is null;
 assert successes=1,'Confirmation must publish exactly one listing';

 perform pg_temp.wa_publish_message(farmer,'guide','publish');
 claim:=public.v2_wa_claim_publish_photo(photo_id,farmer,'png',caption);
 assert claim->>'state'='claimed' and public.v2_wa_publish_photo_permitted(photo_id,farmer);
 assert not public.v2_wa_publish_photo_permitted(photo_id,buyer);
 assert public.v2_wa_claim_publish_photo(photo_id,farmer,'png',caption)->>'state'='busy';
 insert into storage.objects(bucket_id,name) values('v2-produce-photos',claim->>'path');
 assert public.v2_wa_draft_photo(farmer,photo_id) is null;
 assert public.v2_wa_prepare(photo_id,farmer,'publish_photo','');
 assert not public.v2_wa_prepare(photo_id,farmer,'publish_photo','');
 assert not exists(select 1 from private.v2_lots where crop='Turnips');
 select o.reply into strict draft from private.wa_relay_outbox o where o.message_hash=photo_id;
 assert draft->>'body' like '%Photo attached.%';
 assert draft->>'photo_draft'=photo_id;
 assert public.v2_wa_draft_photo(farmer,photo_id)=claim->>'path';
 assert public.v2_wa_draft_photo(buyer,photo_id) is null;
 assert pg_temp.wa_publish_message(farmer,'button',draft->'buttons'->0->>'id')->>'body' like 'Produce published%';
 assert (select count(*)=1 from private.v2_lots where crop='Turnips' and total_kg=2.5
  and price_paise_per_kg=3550 and photo_path=claim->>'path' and harvest_date=india_today);
 assert not exists(select 1 from private.v2_wa_publish_photos where message_hash=photo_id);
 assert public.v2_wa_draft_photo(farmer,photo_id) is null;
 select id into strict photo_lot from private.v2_lots where photo_path=claim->>'path';
 assert public.v2_wa_photo(buyer,photo_lot)=claim->>'path';
 perform pg_temp.wa_publish_message(buyer,'guide','HI');
 perform pg_temp.wa_publish_menu(buyer,'browse');
 for page in 1..30 loop
  exit when exists(select 1 from private.wa_links l join private.v2_wa_state s on s.user_id=l.user_id
   where l.phone=buyer and s.actions @> jsonb_build_array(jsonb_build_object('act','product','lot',photo_lot)));
  perform pg_temp.wa_publish_menu(buyer,'browse');
 end loop;
 draft:=pg_temp.wa_publish_menu(buyer,'product','lot',photo_lot::text);
 assert draft->>'photo_lot'=photo_lot::text and draft?'buttons';
 draft:=pg_temp.wa_publish_message(farmer,'guide','HI');
 assert draft->'list' @> '[{"title":"My inventory"}]'::jsonb;
 draft:=pg_temp.wa_publish_menu(farmer,'farm');
 assert draft->>'body' like 'My inventory%' and draft->>'body' not like '%https://%';
 for page in 1..30 loop
  exit when exists(select 1 from private.wa_links l join private.v2_wa_state s on s.user_id=l.user_id
   where l.phone=farmer and s.actions @> jsonb_build_array(jsonb_build_object('act','farm_lot','lot',photo_lot)));
  draft:=pg_temp.wa_publish_menu(farmer,'farm','cursor',
   (select (j->'cursor')::text from private.wa_links l join private.v2_wa_state s on s.user_id=l.user_id,
    lateral jsonb_array_elements(s.actions) j where l.phone=farmer and j->>'act'='farm' and j?'cursor'));
 end loop;
 update private.v2_lots set published=false where id=photo_lot;
 draft:=pg_temp.wa_publish_menu(farmer,'farm_lot','lot',photo_lot::text);
 assert draft->>'photo_lot'=photo_lot::text and draft?'buttons';
 assert draft->>'body' like '%2.5 kg available%Hidden from marketplace';
 assert public.v2_wa_photo(farmer,photo_lot)=claim->>'path';
 assert public.v2_wa_photo(buyer,photo_lot) is null;
 assert public.v2_wa_photo('919000081199',photo_lot) is null;

 -- Manage the hidden crop through the same buttons and list actions used in chat.
 draft:=pg_temp.wa_publish_message(farmer,'button',draft->'buttons'->0->>'id');
 assert draft->'list' @> '[{"title":"Show crop"}]'::jsonb;
 draft:=pg_temp.wa_publish_menu(farmer,'farm_visibility');
 assert not (select published from private.v2_lots where id=photo_lot),'Showing requires confirmation';
 draft:=pg_temp.wa_publish_message(farmer,'button',draft->'buttons'->1->>'id');
 assert not (select published from private.v2_lots where id=photo_lot),'Cancelling must preserve visibility';
 draft:=pg_temp.wa_publish_message(farmer,'button',draft->'buttons'->0->>'id');
 draft:=pg_temp.wa_publish_menu(farmer,'farm_visibility');
 draft:=pg_temp.wa_publish_message(farmer,'button',draft->'buttons'->0->>'id');
 assert draft->>'body' like 'Crop set to visible.%';
 assert public.v2_wa_photo(buyer,photo_lot)=claim->>'path';

 draft:=pg_temp.wa_publish_message(farmer,'button',draft->'buttons'->0->>'id');
 draft:=pg_temp.wa_publish_menu(farmer,'farm_price');
 assert draft->>'body' like '%Enter the new price%';
 foreach confirm_id in array array['0','-1','42.501','21474836.48','NaN','1e2'] loop
  draft:=pg_temp.wa_publish_message(farmer,'guide',confirm_id);
  assert draft->>'body' like 'Enter a positive price%';
 end loop;
 draft:=pg_temp.wa_publish_message(farmer,'guide','₹४२.५०');
 assert draft->>'body' like '%₹35.5 → ₹42.5%';
 assert (select price_paise_per_kg from private.v2_lots where id=photo_lot)=3550;
 draft:=pg_temp.wa_publish_message(farmer,'button',draft->'buttons'->0->>'id');
 assert draft->>'body' like 'Price updated.%' and draft->>'photo_lot'=photo_lot::text;
 assert (select price_paise_per_kg from private.v2_lots where id=photo_lot)=4250;

 draft:=pg_temp.wa_publish_message(farmer,'button',draft->'buttons'->0->>'id');
 draft:=pg_temp.wa_publish_menu(farmer,'farm_visibility');
 update private.v2_lots set price_paise_per_kg=4300 where id=photo_lot;
 draft:=pg_temp.wa_publish_message(farmer,'button',draft->'buttons'->0->>'id');
 assert draft->>'body' like 'This listing changed.%';
 assert (select published and price_paise_per_kg=4300 from private.v2_lots where id=photo_lot);
 draft:=pg_temp.wa_publish_message(farmer,'button',draft->'buttons'->0->>'id');
 draft:=pg_temp.wa_publish_menu(farmer,'farm_visibility');
 confirm_id:=draft->'buttons'->0->>'id';
 draft:=pg_temp.wa_publish_message(farmer,'button',confirm_id);
 assert draft->>'body' like 'Crop hidden.%';
 assert public.v2_wa_photo(buyer,photo_lot) is null;
 perform pg_temp.wa_publish_message(farmer,'button',confirm_id);
 assert (select not published and price_paise_per_kg=4300 and available_kg=2.5 from private.v2_lots where id=photo_lot);
 update private.v2_lots set published=true,price_paise_per_kg=3550 where id=photo_lot;

 perform pg_temp.wa_publish_message(farmer,'guide','publish');
 abandoned:=public.v2_wa_claim_publish_photo(abandoned_id,farmer,'png',caption);
 assert abandoned->>'state'='claimed';
 perform pg_temp.wa_publish_message(farmer,'guide','HI');
 assert not public.v2_wa_publish_photo_permitted(abandoned_id,farmer),'Leaving the draft must invalidate photo processing';
 update private.v2_wa_publish_photos set expires_at=now()-interval '1 minute' where message_hash=abandoned_id;
 assert (abandoned->>'path')=any(public.v2_wa_expired_publish_photos());
 assert not ((claim->>'path')=any(public.v2_wa_expired_publish_photos())),'Published photo must never be cleaned';
 perform set_config('TimeZone',original_timezone,true);
end
$$;

savepoint whatsapp_rating_pages;

do $$
declare
 buyer constant text:='919000081100';
 seller private.v2_sellers%rowtype;
 checkout_key uuid;
 order_key uuid;
 first_line uuid;
 sixth_line uuid;
 seventh_line uuid;
 seventh_crop text;
 reply jsonb;
begin
 select * into strict seller from private.v2_sellers where display_name='Cutover test farm';
 insert into private.v2_checkouts(customer_id,request_id,cart_revision,address,created_at)
 values('08110000-0000-4000-8000-000000000003',gen_random_uuid(),1,'Rating page fixture',
        transaction_timestamp()+interval '2 minutes')
 returning id into checkout_key;
 insert into private.v2_orders(checkout_id,seller_id,status,gross_paise,farmer_paise)
 values(checkout_key,seller.id,'delivered',21000,21000) returning id into order_key;
 with lots as (
  insert into private.v2_lots(seller_id,request_id,crop,grade,harvest_date,
    original_price_paise_per_kg,price_paise_per_kg,total_kg,available_kg,delivered_kg)
  select seller.id,gen_random_uuid(),'Rating crop '||n,'A',current_date,3000,3000,1,0,1
  from generate_series(1,7) n returning id,crop
 )
 insert into private.v2_order_lines(order_id,lot_id,crop,grade,seller_name,quantity_kg,price_paise,gross_paise)
 select order_key,lots.id,lots.crop,'A',seller.display_name,1,3000,3000 from lots;
 select id into strict first_line from private.v2_order_lines where order_id=order_key order by id limit 1;
 select id into strict sixth_line from private.v2_order_lines where order_id=order_key order by id offset 5 limit 1;
 select id,crop into strict seventh_line,seventh_crop from private.v2_order_lines where order_id=order_key order by id offset 6 limit 1;

 perform pg_temp.wa_publish_message(buyer,'guide','HI');
 perform pg_temp.wa_publish_menu(buyer,'orders');
 reply:=pg_temp.wa_publish_menu(buyer,'order','order',order_key::text);
 assert jsonb_array_length(reply->'list')=7,'Two ratings, next page, items, support, timeline and main menu must fit';
 assert reply->'list'->2->>'title'='Next page';
 assert (reply->>'body') not like '%https://%';
 reply:=pg_temp.wa_publish_menu(buyer,'orderitems');
 assert reply->>'body' like 'Order items · #%';
 assert (reply->>'body') not like ('%'||seventh_crop||'%');
 reply:=pg_temp.wa_publish_menu(buyer,'orderitems','offset','5');
 assert reply->>'body' like '%'||seventh_crop||' · 1 kg · ₹30.00%';
 assert reply->'list' @> '[{"title":"Previous page"}]'::jsonb;
 reply:=pg_temp.wa_publish_menu(buyer,'orderitems','offset','0');
 assert (reply->>'body') not like ('%'||seventh_crop||'%');
 perform pg_temp.wa_publish_menu(buyer,'order');

 -- A rating from the website between taps must not shift the next WhatsApp page.
 insert into private.v2_reviews(line_id,stars) values(first_line,4);
 reply:=pg_temp.wa_publish_menu(buyer,'reviewpage');
 assert jsonb_array_length(reply->'list')=6,'Five remaining items and a back action must fit';
 reply:=pg_temp.wa_publish_menu(buyer,'reviewchoose','line',sixth_line::text);
 assert reply->>'body' like 'Rate produce · Rating crop %';
 reply:=pg_temp.wa_publish_menu(buyer,'rating','stars','5');
 assert (select stars from private.v2_reviews where line_id=sixth_line)=5;
 assert (select count(*) from private.v2_reviews where line_id=seventh_line)=0;
 perform pg_temp.wa_publish_menu(buyer,'reviewchoose','line',seventh_line::text);
 perform pg_temp.wa_publish_menu(buyer,'rating','stars','3');
 assert (select stars from private.v2_reviews where line_id=seventh_line)=3;
end
$$;

-- Drive both role menus in each language through the same opaque list action as a handset.
do $$
declare
 buyer constant text:='919000081100';
 farmer constant text:='919000081102';
 expected record;
 order_key uuid;
 lot_key uuid;
 reply jsonb;
begin
 select o.id into strict order_key from private.v2_orders o
 join private.v2_checkouts c on c.id=o.checkout_id where c.address='Rating page fixture';
 insert into private.v2_order_events(order_id,status,created_at)
 values(order_key,'delivered','2026-11-29T08:00:00Z');
 assert not has_function_privilege('authenticated','private.v2_wa_market_text(text,text)','EXECUTE');

 for expected in
  select * from (values
   ('en','Delivered','Delivered','Pending','Stock, price or order changed','Main menu','Order items'),
   ('kn','ವಿತರಿಸಲಾಗಿದೆ','ವಿತರಿಸಿದ ಆರ್ಡರ್‌ಗಳು','ಬಾಕಿ ಆರ್ಡರ್‌ಗಳು','ದಾಸ್ತಾನು, ಬೆಲೆ ಅಥವಾ ಆರ್ಡರ್ ಬದಲಾಗಿದೆ','ಮುಖ್ಯ ಮೆನು','ಆರ್ಡರ್ ವಸ್ತುಗಳು'),
   ('te','అందించారు','అందించిన ఆర్డర్లు','పెండింగ్ ఆర్డర్లు','స్టాక్, ధర లేదా ఆర్డర్ మారింది','ప్రధాన మెను','ఆర్డర్ వస్తువులు'),
   ('hi','पहुँचा दिया','पहुँचाए गए ऑर्डर','लंबित ऑर्डर','स्टॉक, कीमत या ऑर्डर बदल गया है','मुख्य मेनू','ऑर्डर के आइटम')
  ) messages(lang,status,delivered,pending,changed,home,items)
 loop
  perform pg_temp.wa_publish_message(buyer,'guide','HI');
  perform pg_temp.wa_publish_menu(buyer,'language');
  perform pg_temp.wa_publish_menu(buyer,'setlang','lang',expected.lang);
  reply:=pg_temp.wa_publish_menu(buyer,'orders');
  assert (reply->'list'->0->>'title') like '% · #'||left(order_key::text,8);
  assert reply->>'body' like '%#'||left(order_key::text,8)||' · '||expected.status||'%';
  assert char_length(reply->'list'->0->>'title')<=24;
  reply:=pg_temp.wa_publish_menu(buyer,'order','order',order_key::text);
  assert split_part(reply->>'body',E'\n',1)='Cutover test farm';
  assert split_part(reply->>'body',E'\n',2) like expected.status||' · ₹%';
  assert reply->>'body' like '%29-11-2026 13:30 IST%';
  assert (reply->>'body') not like '%https://%';
  assert reply->'list' @> jsonb_build_array(jsonb_build_object('title',expected.items));
  reply:=pg_temp.wa_publish_menu(buyer,'orderitems');
  assert reply->>'body' like expected.items||' · #%';
  perform pg_temp.wa_publish_menu(buyer,'order');

  perform pg_temp.wa_publish_menu(buyer,'menu');
  perform pg_temp.wa_publish_menu(buyer,'browse');
  select (item->>'lot')::uuid into strict lot_key
  from private.wa_links w join private.v2_wa_state s on s.user_id=w.user_id
  cross join lateral jsonb_array_elements(s.actions) item
  where w.phone=buyer and item->>'act'='product' limit 1;
  update private.v2_lots set published=false where id=lot_key;
  reply:=pg_temp.wa_publish_menu(buyer,'product','lot',lot_key::text);
  assert reply->>'body' like expected.changed||'%';
  assert reply->'list'->0->>'title'=expected.home;
  update private.v2_lots set published=true where id=lot_key;

  perform pg_temp.wa_publish_message(farmer,'guide','HI');
  perform pg_temp.wa_publish_menu(farmer,'language');
  perform pg_temp.wa_publish_menu(farmer,'setlang','lang',expected.lang);
  reply:=pg_temp.wa_publish_menu(farmer,'earnings');
  assert split_part(reply->>'body',E'\n',2) like expected.delivered||' ₹%';
  assert split_part(reply->>'body',E'\n',3) like expected.pending||' ₹%';
  perform pg_temp.wa_publish_menu(farmer,'menu');
  perform pg_temp.wa_publish_menu(farmer,'orders');
  perform pg_temp.wa_publish_menu(farmer,'order','order',order_key::text);
  reply:=pg_temp.wa_publish_menu(farmer,'orderitems');
  assert reply->>'body' like expected.items||' · #%';
 end loop;
end
$$;

rollback to savepoint whatsapp_rating_pages;
release savepoint whatsapp_rating_pages;

savepoint whatsapp_custom_quantity;

do $$
declare
 buyer constant text:='919000081100';
 buyer_id constant uuid:='08110000-0000-4000-8000-000000000003';
 lot_key constant uuid:='00000000-0000-4000-8000-000000000001';
 sample text;
 reply jsonb;
begin
 insert into private.v2_lots(id,seller_id,request_id,crop,grade,harvest_date,
  original_price_paise_per_kg,price_paise_per_kg,total_kg,available_kg)
 select lot_key,id,gen_random_uuid(),'Custom weight crop','A',current_date,3000,3000,4,4
 from private.v2_sellers where display_name='Cutover test farm';

 -- Numbers typed outside the quantity screen must never mutate a cart.
 perform pg_temp.wa_publish_message(buyer,'guide','1.5');
 assert not exists(select 1 from private.v2_cart_lines where customer_id=buyer_id and lot_id=lot_key);

 perform pg_temp.wa_publish_menu(buyer,'browse');
 reply:=pg_temp.wa_publish_menu(buyer,'product','lot',lot_key::text);
 reply:=pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->0->>'id');
 assert reply->>'body' like '%type a number%' and reply->>'body' like '%0.001–4 kg%';
 assert jsonb_array_length(reply->'list')=4,'The existing three weight presets and Back must remain';
 foreach sample in array array['0','5','NaN','1e0','1.2345','1.5 bananas'] loop
  reply:=pg_temp.wa_publish_message(buyer,'guide',sample);
  assert reply->>'body' like 'Enter a weight in range%';
  assert not exists(select 1 from private.v2_cart_lines where customer_id=buyer_id and lot_id=lot_key);
 end loop;
 reply:=pg_temp.wa_publish_message(buyer,'guide','१.५ kg');
 assert reply->>'body' like '%Custom weight crop%' and reply->>'body' like '%1.500 kg%';
 assert (select quantity_kg=1.5 and quoted_price=3000 from private.v2_cart_lines where customer_id=buyer_id and lot_id=lot_key);
 assert (select available_kg=4 and reserved_kg=0 from private.v2_lots where id=lot_key);

 reply:=pg_temp.wa_publish_menu(buyer,'cartitem','lot',lot_key::text);
 perform pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->0->>'id');
 update private.v2_carts set revision=revision+1 where customer_id=buyer_id;
 reply:=pg_temp.wa_publish_message(buyer,'guide','2.75');
 assert reply->>'body' like 'Stock, price or order changed%';
 assert (select quantity_kg=1.5 from private.v2_cart_lines where customer_id=buyer_id and lot_id=lot_key);

 perform pg_temp.wa_publish_menu(buyer,'menu');
 perform pg_temp.wa_publish_menu(buyer,'cart');
 reply:=pg_temp.wa_publish_menu(buyer,'cartitem','lot',lot_key::text);
 perform pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->0->>'id');
 update private.v2_lots set price_paise_per_kg=3100 where id=lot_key;
 reply:=pg_temp.wa_publish_message(buyer,'guide','2.75');
 assert reply->>'body' like 'Stock, price or order changed%';
 assert (select quantity_kg=1.5 and quoted_price=3000 from private.v2_cart_lines where customer_id=buyer_id and lot_id=lot_key);

 perform pg_temp.wa_publish_menu(buyer,'menu');
 perform pg_temp.wa_publish_menu(buyer,'cart');
 reply:=pg_temp.wa_publish_menu(buyer,'cartitem','lot',lot_key::text);
 perform pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->0->>'id');
 update private.v2_wa_state set expires_at=clock_timestamp()-interval '1 second' where user_id=buyer_id;
 reply:=pg_temp.wa_publish_message(buyer,'guide','3.25');
 assert reply->>'body' like 'This choice expired%';
 assert (select quantity_kg=1.5 from private.v2_cart_lines where customer_id=buyer_id and lot_id=lot_key);

 perform pg_temp.wa_publish_menu(buyer,'menu');
 perform pg_temp.wa_publish_menu(buyer,'cart');
 reply:=pg_temp.wa_publish_menu(buyer,'cartitem','lot',lot_key::text);
 perform pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->0->>'id');
 perform pg_temp.wa_publish_message(buyer,'guide','2.75');
 assert (select quantity_kg=2.75 and quoted_price=3100 from private.v2_cart_lines where customer_id=buyer_id and lot_id=lot_key);
end
$$;

rollback to savepoint whatsapp_custom_quantity;
release savepoint whatsapp_custom_quantity;
