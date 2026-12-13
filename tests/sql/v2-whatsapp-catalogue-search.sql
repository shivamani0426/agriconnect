savepoint whatsapp_catalogue_search;

do $$
declare
 buyer constant text:='919000081100';
 buyer_id constant uuid:='08110000-0000-4000-8000-000000000003';
 fourth_lot constant uuid:='00000000-0000-4000-8000-000000003004';
 seller uuid;
 reply jsonb;
 choices jsonb;
begin
 select id into strict seller from private.v2_sellers where display_name='Cutover test farm';
 insert into private.v2_lots(id,seller_id,request_id,crop,grade,harvest_date,
  original_price_paise_per_kg,price_paise_per_kg,total_kg,available_kg,delivered_kg,published)
 select ('00000000-0000-4000-8000-00000000300'||n)::uuid,seller,gen_random_uuid(),'Chat zucchini '||n,
  case when n=5 then 'A' else 'B' end,current_date,3000,3000,5,
  case when n=7 then 0 else 5 end,case when n=7 then 5 else 0 end,n<>6
 from generate_series(1,7) n;

 reply:=pg_temp.wa_publish_message(buyer,'guide','HI');
 assert reply->'list' @> '[{"title":"Find produce"}]'::jsonb;
 reply:=pg_temp.wa_publish_menu(buyer,'find_produce');
 assert (reply->>'body') like 'Type a crop or farmer name%';
 reply:=pg_temp.wa_publish_message(buyer,'guide',repeat('x',101));
 assert (reply->>'body') like 'Enter a name of up to 100 characters%';
 reply:=pg_temp.wa_publish_message(buyer,'guide','  Chat ZUCCHINI  ');
 assert (reply->>'body') like 'Search results · Chat ZUCCHINI%';
 assert jsonb_array_length(reply->'list')=7;

 perform pg_temp.wa_publish_menu(buyer,'catalogue_grade');
 reply:=pg_temp.wa_publish_menu(buyer,'browse','grade','B');
 assert (reply->>'body') like '%Grade B%';
 reply:=pg_temp.wa_publish_menu(buyer,'browse');
 select actions into strict choices from private.v2_wa_state where user_id=buyer_id;
 assert jsonb_array_length(jsonb_path_query_array(choices,'$[*] ? (@.act == "product")'))=1;
 assert choices @> jsonb_build_array(jsonb_build_object('act','product','lot',fourth_lot));
 assert not (choices @> '[{"act":"browse"}]'::jsonb);

 reply:=pg_temp.wa_publish_menu(buyer,'product','lot',fourth_lot::text);
 assert (reply->>'body') like 'Chat zucchini 4%';
 reply:=pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->1->>'id');
 assert (reply->>'body') like 'Search results · Chat ZUCCHINI%Grade B%';
 assert (select actions @> jsonb_build_array(jsonb_build_object('act','product','lot',fourth_lot))
  from private.v2_wa_state where user_id=buyer_id);

 perform pg_temp.wa_publish_menu(buyer,'catalogue_grade');
 reply:=pg_temp.wa_publish_menu(buyer,'browse','grade','C');
 assert (reply->>'body') like '%No produce matches%';
 perform pg_temp.wa_publish_menu(buyer,'find_produce');
 reply:=pg_temp.wa_publish_message(buyer,'guide','cutover TEST farm');
 assert (reply->>'body') like 'Search results · cutover TEST farm%Grade C%';
 perform pg_temp.wa_publish_menu(buyer,'catalogue_grade');
 reply:=pg_temp.wa_publish_menu(buyer,'browse','grade','B');
 assert jsonb_array_length(reply->'list')>=6;
end
$$;

rollback to savepoint whatsapp_catalogue_search;
release savepoint whatsapp_catalogue_search;
