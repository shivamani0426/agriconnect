savepoint whatsapp_order_history;

do $$
declare
 buyer constant text:='919000081100';
 newest jsonb;
 second_page jsonb;
 reply jsonb;
 menu_id text;
 farm_key uuid;
 order_key uuid;
 stale_cancel text;
begin
 select id into strict farm_key from private.v2_sellers where display_name='Cutover test farm';
 with checkout_fixtures as (
  insert into private.v2_checkouts(customer_id,request_id,cart_revision,address,created_at)
  select '08110000-0000-4000-8000-000000000003',gen_random_uuid(),0,
   'Order history test address',transaction_timestamp()+interval '1 day'
  from generate_series(1,9)
  returning id
 )
 insert into private.v2_orders(checkout_id,seller_id,status)
 select id,farm_key,'pending' from checkout_fixtures;

 perform pg_temp.wa_publish_message(buyer,'guide','HI');
 newest:=pg_temp.wa_publish_menu(buyer,'orders');
 select row->>'id' into strict menu_id from jsonb_array_elements(newest->'list') row
 where row->>'title'='Next page';
 second_page:=pg_temp.wa_publish_message(buyer,'list',menu_id);
 assert jsonb_array_length(second_page->'list')=7;
 assert second_page->>'body'<>newest->>'body';
 assert second_page->'list' @> '[{"title":"Next page"},{"title":"Previous page"}]'::jsonb;

 reply:=pg_temp.wa_publish_message(buyer,'list',second_page->'list'->0->>'id');
 select row->>'id' into strict menu_id from jsonb_array_elements(reply->'list') row
 where row->>'title'='Go back';
 reply:=pg_temp.wa_publish_message(buyer,'list',menu_id);
 assert reply->>'body'=second_page->>'body','Go back from the order must preserve its history page';
 select row->>'id' into strict menu_id from jsonb_array_elements(reply->'list') row
 where row->>'title'='Previous page';
 reply:=pg_temp.wa_publish_message(buyer,'list',menu_id);
 assert reply->>'body'=newest->>'body','Previous page must return to the newest orders';
 select (actions->0->>'order')::uuid into strict order_key from private.v2_wa_state
 where user_id='08110000-0000-4000-8000-000000000003';
 perform pg_temp.wa_publish_message(buyer,'list',reply->'list'->0->>'id');
 reply:=pg_temp.wa_publish_menu(buyer,'cancelcheck','order',order_key::text);
 stale_cancel:=reply->'buttons'->0->>'id';
 perform set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000002',true);
 perform public.v2_transition(order_key,'accepted');
 perform public.v2_transition(order_key,'packed');
 reply:=pg_temp.wa_publish_message(buyer,'button',stale_cancel);
 assert reply->>'body' like '%This choice expired or changed.%Packed%';
 assert not (reply->'list' @> '[{"title":"Cancel order"}]'::jsonb);
 assert (select status='packed' and payment_status='simulated_paid' from private.v2_orders where id=order_key);
end
$$;

rollback to savepoint whatsapp_order_history;
release savepoint whatsapp_order_history;
