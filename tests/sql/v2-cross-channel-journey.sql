-- Drive one order through both public web RPCs and the WhatsApp relay.
savepoint cross_channel_journey;

do $$
declare
 farmer uuid:=gen_random_uuid();
 second_farmer uuid:=gen_random_uuid();
 customer uuid:=gen_random_uuid();
 farmer_phone constant text:='919000093101';
 customer_phone constant text:='919000093102';
 photo_id text:=encode(sha256(convert_to(gen_random_uuid()::text,'UTF8')),'hex');
 india_day date:=(now() at time zone 'Asia/Kolkata')::date;
 primary_lot uuid;
 secondary_lot uuid;
 primary_order uuid;
 secondary_order uuid;
 photo_path text;
 claim jsonb;
 reply jsonb;
 history jsonb;
 cart jsonb;
 receipt_reference text;
 farmer_response constant text:='I can bring the remaining produce today.';
begin
 insert into auth.users(id,email) values
  (farmer,farmer||'@example.test'),(second_farmer,second_farmer||'@example.test'),(customer,customer||'@example.test');
 insert into public.profiles(id,display_name,account_role) values
  (farmer,'Journey farmer','farmer'),(second_farmer,'Journey second farmer','farmer'),(customer,'Journey buyer','customer');
 insert into private.wa_links(user_id,phone) values(farmer,farmer_phone),(customer,customer_phone);

 -- Create the seller and publish from WhatsApp. Storage metadata here represents
 -- the private object written by the separately tested photo transport.
 perform pg_temp.wa_publish_message(farmer_phone,'guide','HI');
 perform pg_temp.wa_publish_menu(farmer_phone,'publish_start');
 reply:=pg_temp.wa_publish_message(farmer_phone,'guide','Journey Orchard');
 perform pg_temp.wa_publish_message(farmer_phone,'button',reply->'buttons'->0->>'id');
 perform pg_temp.wa_publish_menu(farmer_phone,'publish_start');
 claim:=public.v2_wa_claim_publish_photo(photo_id,farmer_phone,'jpg','Journey Pear | 5 | 40 | A | '||india_day);
 assert claim->>'state'='claimed';
 photo_path:=claim->>'path';
 insert into storage.objects(bucket_id,name) values('v2-produce-photos',photo_path);
 assert public.v2_wa_prepare(photo_id,farmer_phone,'publish_photo','');
 select o.reply into strict reply from private.wa_relay_outbox o where o.message_hash=photo_id;
 assert reply->>'photo_draft'=photo_id and public.v2_wa_draft_photo(farmer_phone,photo_id)=photo_path;
 assert public.v2_wa_draft_photo(customer_phone,photo_id) is null;
 reply:=pg_temp.wa_publish_message(farmer_phone,'button',reply->'buttons'->0->>'id');
 assert (reply->>'body') like 'Produce published%';
 assert public.v2_wa_draft_photo(farmer_phone,photo_id) is null;
 perform set_config('request.jwt.claim.sub',farmer::text,true);
 select inv.lot_id into strict primary_lot from public.v2_my_inventory() inv where inv.crop='Journey Pear';

 perform set_config('request.jwt.claim.sub',second_farmer::text,true);
 perform public.v2_register_seller('Journey Field');
 secondary_lot:=public.v2_publish_lot('Journey Bean','B',india_day,3000,5,gen_random_uuid());
 perform set_config('request.jwt.claim.sub',customer::text,true);
 assert public.v2_photo_path(primary_lot)=photo_path;
 assert (select listed.has_photo from public.v2_search_catalogue('Journey Pear',null,10,'A') listed
  where listed.lot_id=primary_lot);

 -- Update one shared cart from WhatsApp and add a second farmer's crop from web.
 perform pg_temp.wa_publish_message(customer_phone,'guide','HI');
 perform pg_temp.wa_publish_menu(customer_phone,'find_produce');
 perform pg_temp.wa_publish_message(customer_phone,'guide','Journey Pear');
 reply:=pg_temp.wa_publish_menu(customer_phone,'product','lot',primary_lot::text);
 assert reply->>'photo_lot'=primary_lot::text;
 perform pg_temp.wa_publish_message(customer_phone,'button',reply->'buttons'->0->>'id');
 perform pg_temp.wa_publish_message(customer_phone,'guide','1.5');
 cart:=public.v2_cart();
 assert (cart->'lines'->0->>'quantity_kg')::numeric=1.5;
 perform public.v2_cart_set(secondary_lot,1,3000,(cart->>'revision')::bigint);
 perform pg_temp.wa_publish_message(customer_phone,'guide','HI');
 reply:=pg_temp.wa_publish_menu(customer_phone,'cart');
 assert (reply->>'body') like '%Journey Pear%' and (reply->>'body') like '%Journey Bean%';
 perform pg_temp.wa_publish_menu(customer_phone,'address');
 reply:=pg_temp.wa_publish_message(customer_phone,'guide','Journey demo delivery address');
 reply:=pg_temp.wa_publish_message(customer_phone,'button',reply->'buttons'->0->>'id');
 assert (reply->>'body') like 'Demo order placed%Demo total · ₹90.00%';
 history:=public.v2_order_history(null,null,20);
 assert jsonb_array_length(history)=2 and jsonb_array_length(public.v2_cart()->'lines')=0;
 select (value->>'id')::uuid into strict primary_order from jsonb_array_elements(history) where value->>'seller_name'='Journey Orchard';
 select (value->>'id')::uuid into strict secondary_order from jsonb_array_elements(history) where value->>'seller_name'='Journey Field';
 receipt_reference:='#'||left(primary_order::text,8);
 assert strpos(reply->>'body',receipt_reference)>0 and strpos(reply->>'body','#'||left(secondary_order::text,8))>0;
 assert (select inv.reserved_kg=1.5 from private.v2_lots inv where inv.id=primary_lot);
 perform public.v2_transition(secondary_order,'cancelled');
 assert (select inv.available_kg=5 and inv.reserved_kg=0 from private.v2_lots inv where inv.id=secondary_lot);

 -- The seller uses WhatsApp for acceptance and packing and web for dispatch and arrival.
 perform pg_temp.wa_publish_message(farmer_phone,'guide','HI');
 perform pg_temp.wa_publish_menu(farmer_phone,'orders');
 perform pg_temp.wa_publish_menu(farmer_phone,'order','order',primary_order::text);
 perform pg_temp.wa_publish_menu(farmer_phone,'transition','next','accepted');
 perform pg_temp.wa_publish_menu(farmer_phone,'order','order',primary_order::text);
 perform pg_temp.wa_publish_menu(farmer_phone,'transition','next','packed');
 perform set_config('request.jwt.claim.sub',farmer::text,true);
 history:=public.v2_order_history(null,null,20);
 assert jsonb_array_length(history)=1 and history->0->>'id'=primary_order::text;
 perform public.v2_transition(primary_order,'dispatched');
 perform public.v2_transition(primary_order,'arrived');

 -- A report in chat pauses receipt, a web reply appears in chat, and the
 -- final receipt confirmation and rating appear on the website.
 perform pg_temp.wa_publish_message(customer_phone,'guide','HI');
 perform pg_temp.wa_publish_menu(customer_phone,'orders');
 perform pg_temp.wa_publish_menu(customer_phone,'order','order',primary_order::text);
 reply:=pg_temp.wa_publish_menu(customer_phone,'order_timeline');
 assert (reply->>'body') like '%'||receipt_reference||'%On the way% IST%Arrived% IST%';
 perform pg_temp.wa_publish_menu(customer_phone,'order');
 perform pg_temp.wa_publish_menu(customer_phone,'issue');
 perform pg_temp.wa_publish_menu(customer_phone,'issue_write','category','wrong_items');
 reply:=pg_temp.wa_publish_message(customer_phone,'guide','Some produce was missing.');
 perform pg_temp.wa_publish_message(customer_phone,'button',reply->'buttons'->0->>'id');
 perform pg_temp.wa_publish_menu(customer_phone,'order');
 reply:=pg_temp.wa_publish_menu(customer_phone,'order_timeline');
 assert (reply->>'body') like '%Order issue under review%';
 perform public.v2_respond_order_dispute(primary_order,farmer_response);
 reply:=pg_temp.wa_publish_menu(customer_phone,'issue');
 assert strpos(reply->>'body',farmer_response)>0;
 reply:=pg_temp.wa_publish_menu(customer_phone,'issue_decide','accept','true');
 perform pg_temp.wa_publish_message(customer_phone,'button',reply->'buttons'->0->>'id');
 perform pg_temp.wa_publish_menu(customer_phone,'order');
 perform pg_temp.wa_publish_menu(customer_phone,'transition','next','delivered');
 perform pg_temp.wa_publish_menu(customer_phone,'order','order',primary_order::text);
 perform pg_temp.wa_publish_menu(customer_phone,'reviewchoose');
 perform pg_temp.wa_publish_menu(customer_phone,'rating','stars','5');
 perform set_config('request.jwt.claim.sub',customer::text,true);
 select value into strict reply from jsonb_array_elements(public.v2_order_history(null,null,20))
 where value->>'id'=primary_order::text;
 assert reply->>'status'='delivered' and reply->'dispute'->>'status'='resolved';
 assert jsonb_array_length(reply->'events')=6 and reply->'lines'->0->>'stars'='5';
 assert (select inv.available_kg=3.5 and inv.reserved_kg=0 and inv.delivered_kg=1.5
  from private.v2_lots inv where inv.id=primary_lot);
end
$$;

rollback to savepoint cross_channel_journey;
release savepoint cross_channel_journey;
