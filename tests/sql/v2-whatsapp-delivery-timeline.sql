savepoint whatsapp_delivery_timeline;

do $$
declare
 buyer constant text:='919000081100';
 farmer constant text:='919000081102';
 buyer_id constant uuid:='08110000-0000-4000-8000-000000000003';
 seller uuid;
 checkout uuid;
 arrived_order uuid;
 cancelled_order uuid;
 placed_at timestamptz:=date_trunc('minute',transaction_timestamp())+interval '8 minutes';
 placed_label text:=to_char(placed_at at time zone 'Asia/Kolkata','DD-MM-YYYY HH24:MI')||' IST';
 arrived_label text:=to_char((placed_at+interval '4 minutes') at time zone 'Asia/Kolkata','DD-MM-YYYY HH24:MI')||' IST';
 reply jsonb;
 body text;
begin
 assert not has_function_privilege('authenticated','private.v2_wa_delivery_timeline(uuid,text,text,jsonb)','EXECUTE');
 select id into strict seller from private.v2_sellers where display_name='Cutover test farm';
 insert into private.v2_checkouts(customer_id,request_id,cart_revision,address,created_at)
 values(buyer_id,gen_random_uuid(),0,'Timeline test address',placed_at) returning id into checkout;
 insert into private.v2_orders(checkout_id,seller_id,status) values(checkout,seller,'arrived')
 returning id into arrived_order;
 insert into private.v2_order_events(order_id,status,created_at)
 select arrived_order,stage,placed_at+(i-1)*interval '1 minute'
 from unnest(array['pending','accepted','packed','dispatched','arrived']) with ordinality stages(stage,i);

 perform pg_temp.wa_publish_message(buyer,'guide','HI');
 perform pg_temp.wa_publish_menu(buyer,'orders');
 reply:=pg_temp.wa_publish_menu(buyer,'order','order',arrived_order::text);
 assert (reply->>'body') like '%Latest update · '||arrived_label||'%';
 assert reply->'list' @> '[{"title":"Delivery timeline"}]'::jsonb;
 reply:=pg_temp.wa_publish_menu(buyer,'order_timeline');
 body:=reply->>'body';
 assert split_part(body,E'\n',2)='Current status · Arrived';
 assert split_part(body,E'\n',3)='Order placed · '||placed_label;
 assert split_part(body,E'\n',6) like 'On the way · % IST';
 assert split_part(body,E'\n',7)='Arrived · '||arrived_label;
 assert split_part(body,E'\n',8)='Next · Confirm receipt once you have the produce.';
 perform pg_temp.wa_publish_menu(buyer,'order');

 perform pg_temp.wa_publish_message(farmer,'guide','HI');
 perform pg_temp.wa_publish_menu(farmer,'orders');
 perform pg_temp.wa_publish_menu(farmer,'order','order',arrived_order::text);
 reply:=pg_temp.wa_publish_menu(farmer,'order_timeline');
 assert (reply->>'body') like '%Next · Waiting for the customer to confirm receipt.';

 insert into private.v2_order_disputes(order_id,category,details)
 values(arrived_order,'not_received','Trial issue for the delivery timeline.');
 reply:=pg_temp.wa_publish_menu(buyer,'order_timeline');
 assert reply->'list' @> '[{"title":"Order support"}]'::jsonb;
 assert (reply->>'body') like '%Order issue under review.%' and (reply->>'body') not like '%Next · Confirm receipt%';

 insert into private.v2_checkouts(customer_id,request_id,cart_revision,address,created_at)
 values(buyer_id,gen_random_uuid(),0,'Timeline cancellation fixture',placed_at) returning id into checkout;
 insert into private.v2_orders(checkout_id,seller_id,status,payment_status)
 values(checkout,seller,'cancelled','simulated_refunded') returning id into cancelled_order;
 insert into private.v2_order_events(order_id,status,created_at)
 values(cancelled_order,'cancelled',placed_at+interval '1 minute');
 perform pg_temp.wa_publish_message(buyer,'guide','HI');
 perform pg_temp.wa_publish_menu(buyer,'orders');
 perform pg_temp.wa_publish_menu(buyer,'order','order',cancelled_order::text);
 reply:=pg_temp.wa_publish_menu(buyer,'order_timeline');
 body:=reply->>'body';
 assert split_part(body,E'\n',2)='Current status · Cancelled';
 assert split_part(body,E'\n',3)='Order placed · '||placed_label;
 assert split_part(body,E'\n',4) like 'Cancelled · % IST';
 assert split_part(body,E'\n',5)='Demo refund recorded.';
end
$$;

rollback to savepoint whatsapp_delivery_timeline;
release savepoint whatsapp_delivery_timeline;
