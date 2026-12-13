savepoint whatsapp_cart_conflicts;

do $$
declare
 buyer constant text:='919000081100';
 fixture_buyer constant uuid:='08110000-0000-4000-8000-000000000003';
 fixture_address constant text:='Cart conflict fixture address';
 farm_key uuid;
 repriced_lot uuid;
 hidden_lot uuid;
 rev bigint;
 reply jsonb;
 page_one jsonb;
 page_two jsonb;
 menu_id text;
 item_id uuid;
begin
 select id into strict farm_key from private.v2_sellers where display_name='Cutover test farm';
 insert into private.v2_lots(seller_id,request_id,crop,grade,harvest_date,
  original_price_paise_per_kg,price_paise_per_kg,total_kg,available_kg)
 values(farm_key,gen_random_uuid(),'Repriced crop','A',current_date,3000,3000,5,5)
 returning id into repriced_lot;
 insert into private.v2_lots(seller_id,request_id,crop,grade,harvest_date,
  original_price_paise_per_kg,price_paise_per_kg,total_kg,available_kg)
 values(farm_key,gen_random_uuid(),'Hidden crop','A',current_date,3000,3000,5,5)
 returning id into hidden_lot;

 delete from private.v2_cart_lines where customer_id=fixture_buyer;
 rev:=coalesce((select revision from private.v2_carts where customer_id=fixture_buyer),0);
 perform set_config('request.jwt.claim.sub',fixture_buyer::text,true);
 perform private.v2_cart_set(repriced_lot,1.5,3000,rev);
 perform private.v2_cart_set(hidden_lot,1,3000,rev+1);
 perform pg_temp.wa_publish_message(buyer,'guide','HI');
 perform pg_temp.wa_publish_menu(buyer,'cart');
 perform pg_temp.wa_publish_menu(buyer,'address');
 reply:=pg_temp.wa_publish_message(buyer,'guide',fixture_address);
 update private.v2_lots set price_paise_per_kg=4000 where id=repriced_lot;
 update private.v2_lots set published=false where id=hidden_lot;
 reply:=pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->0->>'id');
 assert (reply->>'body') like '%Update or remove the marked items%'
  and (reply->>'body') like '%Repriced crop%Price changed%' and (reply->>'body') like '%Hidden crop%Unavailable%';
 assert not (reply->'list' @> '[{"title":"Checkout"}]'::jsonb);
 assert not exists(select 1 from private.v2_checkouts where address=fixture_address);

 reply:=pg_temp.wa_publish_menu(buyer,'cartitem','lot',repriced_lot::text);
 perform pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->0->>'id');
 update private.v2_lots set price_paise_per_kg=4500 where id=repriced_lot;
 reply:=pg_temp.wa_publish_message(buyer,'guide','2');
 assert (reply->>'body') like '%Repriced crop%Price changed%','Stale quantity prompt did not return the latest cart';
 assert (select quantity_kg=1.5 and quoted_price=3000 from private.v2_cart_lines
  where customer_id=fixture_buyer and lot_id=repriced_lot),'Rejected quantity update changed the cart';
 update private.v2_lots set price_paise_per_kg=4000 where id=repriced_lot;

 reply:=pg_temp.wa_publish_menu(buyer,'cartitem','lot',hidden_lot::text);
 -- Simulate another session updating the cart revision while this button is open.
 perform private.v2_cart_set(repriced_lot,1.5,4000,(private.v2_cart()->>'revision')::bigint);
 reply:=pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->1->>'id');
 assert (reply->>'body') like '%Hidden crop%Unavailable%','Stale remove button did not return the latest cart';
 assert exists(select 1 from private.v2_cart_lines where customer_id=fixture_buyer and lot_id=hidden_lot);
 update private.v2_lots set price_paise_per_kg=4100 where id=repriced_lot;

 reply:=pg_temp.wa_publish_menu(buyer,'cartitem','lot',hidden_lot::text);
 assert reply->'buttons' @> '[{"title":"Go back"},{"title":"Remove item"}]'::jsonb;
 reply:=pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->1->>'id');
 assert (reply->>'body') not like '%Hidden crop%';
 reply:=pg_temp.wa_publish_menu(buyer,'cartitem','lot',repriced_lot::text);
 assert (reply->>'body') like '%₹40 → ₹41/kg';
 perform pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->0->>'id');
 reply:=pg_temp.wa_publish_message(buyer,'guide','1.5');
 assert reply->'list' @> '[{"title":"Checkout"}]'::jsonb;
 assert not ((reply->>'body') like '%Price changed%');
 perform pg_temp.wa_publish_menu(buyer,'address');
 reply:=pg_temp.wa_publish_message(buyer,'guide',fixture_address);
 reply:=pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->0->>'id');
 assert (reply->>'body') like 'Demo order placed%Demo total · ₹61.50%';
 assert (select available_kg=3.5 and reserved_kg=1.5 from private.v2_lots where id=repriced_lot);
 assert (select available_kg=5 and reserved_kg=0 from private.v2_lots where id=hidden_lot);
 for item_id in
  insert into private.v2_lots(seller_id,request_id,crop,grade,harvest_date,
   original_price_paise_per_kg,price_paise_per_kg,total_kg,available_kg)
  select farm_key,gen_random_uuid(),'Page crop '||i,'A',current_date,3000,3000,5,5
  from generate_series(1,7) i returning id
 loop
  perform private.v2_cart_set(item_id,1,3000,(private.v2_cart()->>'revision')::bigint);
 end loop;
 perform pg_temp.wa_publish_message(buyer,'guide','HI');
 page_one:=pg_temp.wa_publish_menu(buyer,'cart');
 select row->>'id' into strict menu_id from jsonb_array_elements(page_one->'list') row
 where row->>'title'='Next page';
 reply:=pg_temp.wa_publish_message(buyer,'list',menu_id);
 assert jsonb_array_length(reply->'list')=7,'Keep all cart controls inside the supported action limit';
 assert reply->'list' @> '[{"title":"Checkout"},{"title":"Next page"},{"title":"Previous page"}]'::jsonb;
 page_two:=reply;
 reply:=pg_temp.wa_publish_message(buyer,'list',reply->'list'->0->>'id');
 reply:=pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->0->>'id');
 select row->>'id' into strict menu_id from jsonb_array_elements(reply->'list') row
 where row->>'title'='Go back';
 reply:=pg_temp.wa_publish_message(buyer,'list',menu_id);
 assert reply->>'body'=page_two->>'body','Go back from an item must preserve its cart page';

 reply:=pg_temp.wa_publish_message(buyer,'list',reply->'list'->0->>'id');
 reply:=pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->0->>'id');
 reply:=pg_temp.wa_publish_message(buyer,'guide','2');
 assert reply->'list' @> '[{"title":"Previous page"}]'::jsonb,'A quantity update must preserve the cart page';
 assert reply->>'body' like '%2 kg%';
 reply:=pg_temp.wa_publish_message(buyer,'list',reply->'list'->0->>'id');
 reply:=pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->1->>'id');
 assert reply->'list' @> '[{"title":"Previous page"}]'::jsonb,'A removal must preserve the cart page';
 select row->>'id' into strict menu_id from jsonb_array_elements(reply->'list') row
 where row->>'title'='Previous page';
 reply:=pg_temp.wa_publish_message(buyer,'list',menu_id);
 assert reply->'list'->0->>'title'=page_one->'list'->0->>'title','Previous page must return to the first cart page';
 assert (select count(*) from private.v2_cart_lines where customer_id=fixture_buyer)=6;
end
$$;

rollback to savepoint whatsapp_cart_conflicts;
release savepoint whatsapp_cart_conflicts;
