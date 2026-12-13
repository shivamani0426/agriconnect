savepoint whatsapp_checkout_receipt;

do $$
declare
 buyer constant text:='919000081100';
 buyer_id constant uuid:='08110000-0000-4000-8000-000000000003';
 other_id constant uuid:='08110000-0000-4000-8000-000000000005';
 fixture_address constant text:='Receipt fixture delivery address';
 actor uuid;
 farm uuid;
 lot uuid;
 placed_checkout uuid;
 placed_order uuid;
 revision bigint;
 reply jsonb;
 confirm_id text;
 receipt_ref text;
begin
 assert not has_function_privilege('authenticated','private.v2_wa_checkout_receipt(uuid,text,uuid,integer)','EXECUTE');
 delete from private.v2_cart_lines where customer_id=buyer_id;
 revision:=coalesce((select c.revision from private.v2_carts c where c.customer_id=buyer_id),0);
 perform set_config('request.jwt.claim.sub',buyer_id::text,true);
 for n in 1..5 loop
  actor:=gen_random_uuid();
  insert into auth.users(id,email) values(actor,actor||'@example.test');
  insert into public.profiles(id,display_name,account_role) values(actor,'Receipt farmer','farmer');
  insert into private.v2_sellers(owner_id,display_name) values(actor,'Receipt farm '||n) returning id into farm;
  insert into private.v2_lots(seller_id,request_id,crop,grade,harvest_date,
   original_price_paise_per_kg,price_paise_per_kg,total_kg,available_kg)
  values(farm,gen_random_uuid(),'Receipt crop '||n,'A',current_date,3000,3000,5,5) returning id into lot;
  perform private.v2_cart_set(lot,1.5,3000,revision);
  revision:=revision+1;
 end loop;
 perform pg_temp.wa_publish_message(buyer,'guide','HI');
 perform pg_temp.wa_publish_menu(buyer,'cart');
 perform pg_temp.wa_publish_menu(buyer,'address');
 reply:=pg_temp.wa_publish_message(buyer,'guide',fixture_address);
 confirm_id:=reply->'buttons'->0->>'id';
 reply:=pg_temp.wa_publish_message(buyer,'button',confirm_id);
 assert (reply->>'body') like 'Demo order placed%Demo total · ₹225.00%No money was charged.%';
 assert strpos(reply->>'body',fixture_address)=0;
 assert jsonb_array_length(reply->'list')=6;
 select c.id into strict placed_checkout from private.v2_checkouts c where c.customer_id=buyer_id and c.address=fixture_address;
 assert (select count(*)=5 and sum(gross_paise)=22500 from private.v2_orders o where o.checkout_id=placed_checkout);
 select o.id,'#'||left(o.id::text,8) into strict placed_order,receipt_ref
 from private.v2_orders o where o.checkout_id=placed_checkout order by o.id offset 4 limit 1;

 reply:=pg_temp.wa_publish_menu(buyer,'checkout_receipt','offset','4');
 assert (reply->>'body') like '%'||receipt_ref||'%₹45.00';
 assert reply->'list' @> '[{"title":"Previous page"},{"title":"My orders"}]'::jsonb;
 reply:=pg_temp.wa_publish_menu(buyer,'order','order',placed_order::text);
 assert (reply->>'body') like '%'||receipt_ref||'%';
 perform pg_temp.wa_publish_message(buyer,'button',confirm_id);
 assert (select count(*)=1 from private.v2_checkouts c where c.customer_id=buyer_id and c.address=fixture_address);

 perform set_config('request.jwt.claim.sub',other_id::text,true);
 begin
  perform private.v2_wa_checkout_receipt(other_id,'en',placed_checkout);
  raise exception 'Foreign checkout receipt was exposed';
 exception when raise_exception then
  if sqlerrm<>'Checkout unavailable' then raise; end if;
 end;
end
$$;

rollback to savepoint whatsapp_checkout_receipt;
release savepoint whatsapp_checkout_receipt;
