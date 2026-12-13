savepoint whatsapp_farmer_rankings;

do $$
declare
 buyer constant text:='919000081100';
 buyer_id constant uuid:='08110000-0000-4000-8000-000000000003';
 target_farm constant uuid:='08110000-0000-4000-8000-000000009301';
 actor uuid;
 farm uuid;
 checkout uuid;
 crop_id uuid;
 name text;
 reply jsonb;
 choices jsonb;
begin
 assert not has_function_privilege('authenticated','private.v2_search_catalogue(text,uuid,integer,text,uuid)','EXECUTE');
 for n in 1..6 loop
  actor:=gen_random_uuid();
  farm:=case when n=1 then target_farm else gen_random_uuid() end;
  name:=case when n<=2 then 'Matching farm name' else 'Ranking farm '||n end;
  insert into auth.users(id,email) values(actor,actor||'@example.test');
  insert into public.profiles(id,display_name,account_role) values(actor,name,'farmer');
  insert into private.v2_sellers(id,owner_id,display_name) values(farm,actor,name);
  insert into private.v2_lots(seller_id,request_id,crop,grade,harvest_date,
   original_price_paise_per_kg,price_paise_per_kg,total_kg,available_kg)
  values(farm,gen_random_uuid(),'Ranking crop '||n,'A',current_date,3000,3000,5,5);
  for sale in 1..(7-n) loop
   insert into private.v2_checkouts(customer_id,request_id,cart_revision,address)
   values(buyer_id,gen_random_uuid(),0,'Ranking fixture address') returning id into checkout;
   insert into private.v2_orders(checkout_id,seller_id,status) values(checkout,farm,'delivered');
  end loop;
 end loop;
 select id into strict crop_id from private.v2_lots where seller_id=target_farm;

 reply:=pg_temp.wa_publish_message(buyer,'guide','HI');
 assert reply->'list' @> '[{"title":"Farmer rankings"}]'::jsonb;
 perform pg_temp.wa_publish_menu(buyer,'rankings');
 reply:=pg_temp.wa_publish_menu(buyer,'rankings','ranking_kind','top_rated');
 assert (reply->>'body') like '%Cutover test farm · 2.22/5 · 3 verified buyers%';
 perform pg_temp.wa_publish_menu(buyer,'rankings');
 reply:=pg_temp.wa_publish_menu(buyer,'rankings','ranking_kind','top_selling');
 assert (reply->>'body') like '%Matching farm name · 6 delivered orders%';
 reply:=pg_temp.wa_publish_menu(buyer,'rankings','ranking_offset','4');
 assert reply->'list' @> '[{"title":"Previous page"}]'::jsonb;
 perform pg_temp.wa_publish_menu(buyer,'rankings','ranking_offset','0');
 reply:=pg_temp.wa_publish_menu(buyer,'browse','seller',target_farm::text);
 assert (reply->>'body') like '%Farmer · Matching farm name%';
 perform pg_temp.wa_publish_menu(buyer,'find_produce');
 perform pg_temp.wa_publish_message(buyer,'guide','Ranking crop');
 perform pg_temp.wa_publish_menu(buyer,'catalogue_grade');
 reply:=pg_temp.wa_publish_menu(buyer,'browse','grade','A');
 select actions into strict choices from private.v2_wa_state where user_id=buyer_id;
 assert jsonb_array_length(jsonb_path_query_array(choices,'$[*] ? (@.act == "product")'))=1;
 assert choices @> jsonb_build_array(jsonb_build_object('act','product','lot',crop_id));
 reply:=pg_temp.wa_publish_menu(buyer,'product','lot',crop_id::text);
 reply:=pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->1->>'id');
 assert (reply->>'body') like '%Farmer · Matching farm name%';
 reply:=pg_temp.wa_publish_menu(buyer,'rankings','ranking_kind','top_selling');
 assert (reply->>'body') like 'Top-selling farmers%';
end
$$;

rollback to savepoint whatsapp_farmer_rankings;
release savepoint whatsapp_farmer_rankings;
