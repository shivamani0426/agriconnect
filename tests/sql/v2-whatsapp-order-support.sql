savepoint whatsapp_order_support;

do $$
declare
 buyer constant text:='919000081100';
 farmer constant text:='919000081102';
 checkout_key uuid;
 order_key uuid;
 reply jsonb;
 confirm_id text;
begin
 insert into private.v2_checkouts(customer_id,request_id,cart_revision,address,created_at)
 values('08110000-0000-4000-8000-000000000003',gen_random_uuid(),0,'WhatsApp support fixture',
  transaction_timestamp()+interval '3 minutes') returning id into checkout_key;
 insert into private.v2_orders(checkout_id,seller_id,status)
 select checkout_key,id,'arrived' from private.v2_sellers where display_name='Cutover test farm'
 returning id into strict order_key;
 assert not has_function_privilege('authenticated','private.v2_wa_issue(uuid,text,text,text,jsonb)','EXECUTE');

 perform pg_temp.wa_publish_message(buyer,'guide','HI');
 perform pg_temp.wa_publish_menu(buyer,'orders');
 reply:=pg_temp.wa_publish_menu(buyer,'order','order',order_key::text);
 assert reply->'list' @> '[{"title":"Report an issue"},{"title":"Confirm receipt"}]'::jsonb;
 perform pg_temp.wa_publish_menu(buyer,'issue');
 perform pg_temp.wa_publish_menu(buyer,'issue_write','category','wrong_items');
 reply:=pg_temp.wa_publish_message(buyer,'guide','bad');
 assert reply->>'body' like '%5–500 characters%';
 reply:=pg_temp.wa_publish_message(buyer,'guide','Some items were missing from the delivery.');
 confirm_id:=reply->'buttons'->0->>'id';
 assert confirm_id is not null;
 assert not exists(select 1 from private.v2_order_disputes where order_id=order_key);
 reply:=pg_temp.wa_publish_message(buyer,'button',confirm_id);
 assert reply->>'body' like '%Waiting for farmer response%';
 perform pg_temp.wa_publish_message(buyer,'button',confirm_id);
 assert (select count(*)=1 from private.v2_order_dispute_events where order_id=order_key);
 perform pg_temp.wa_publish_message(buyer,'guide','HI');
 perform pg_temp.wa_publish_menu(buyer,'orders');
 reply:=pg_temp.wa_publish_menu(buyer,'order','order',order_key::text);
 assert not (reply->'list' @> '[{"title":"Confirm receipt"}]'::jsonb);

 perform pg_temp.wa_publish_message(farmer,'guide','HI');
 perform pg_temp.wa_publish_menu(farmer,'orders');
 perform pg_temp.wa_publish_menu(farmer,'order','order',order_key::text);
 reply:=pg_temp.wa_publish_menu(farmer,'issue');
 assert reply->>'body' like '%Some items were missing%';
 perform pg_temp.wa_publish_menu(farmer,'issue_write','kind','response');
 reply:=pg_temp.wa_publish_message(farmer,'guide','I can send the missing items tomorrow.');
 reply:=pg_temp.wa_publish_message(farmer,'button',reply->'buttons'->0->>'id');
 assert reply->>'body' like '%Waiting for customer decision%';

 reply:=pg_temp.wa_publish_menu(buyer,'issue');
 assert reply->>'body' like '%I can send the missing items tomorrow.%';
 reply:=pg_temp.wa_publish_menu(buyer,'issue_decide','accept','false');
 reply:=pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->0->>'id');
 assert reply->>'body' like '%Waiting for farmer response%';
 perform pg_temp.wa_publish_menu(farmer,'order','order',order_key::text);
 perform pg_temp.wa_publish_menu(farmer,'issue');
 perform pg_temp.wa_publish_menu(farmer,'issue_write','kind','response');
 reply:=pg_temp.wa_publish_message(farmer,'guide','I can bring the missing items this afternoon.');
 perform pg_temp.wa_publish_message(farmer,'button',reply->'buttons'->0->>'id');
 perform pg_temp.wa_publish_menu(buyer,'order','order',order_key::text);
 perform pg_temp.wa_publish_menu(buyer,'issue');
 reply:=pg_temp.wa_publish_menu(buyer,'issue_decide','accept','true');
 confirm_id:=reply->'buttons'->0->>'id';
 -- The customer reopens the issue on web, then the farmer submits a new proposal.
 perform set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000003',true);
 perform public.v2_decide_order_response(order_key,false,'I can bring the missing items this afternoon.');
 perform set_config('request.jwt.claim.sub','08110000-0000-4000-8000-000000000002',true);
 perform public.v2_respond_order_dispute(order_key,'I can deliver a replacement this evening.');
 reply:=pg_temp.wa_publish_message(buyer,'button',confirm_id);
 assert reply->>'body' like '%I can deliver a replacement this evening.%';
 assert (reply->>'body') like '%Latest update · '||(
  select to_char(created_at at time zone 'Asia/Kolkata','DD-MM-YYYY HH24:MI')
  from private.v2_order_dispute_events where order_id=order_key order by id desc limit 1
 )||' IST%';
 assert (select status='responded' from private.v2_order_disputes where order_id=order_key);
 reply:=pg_temp.wa_publish_menu(buyer,'issue_decide','accept','true');
 reply:=pg_temp.wa_publish_message(buyer,'button',reply->'buttons'->0->>'id');
 assert reply->>'body' like '%Issue resolved%';
 reply:=pg_temp.wa_publish_menu(buyer,'order','order',order_key::text);
 assert reply->'list' @> '[{"title":"Confirm receipt"}]'::jsonb;
 assert (select status='resolved' from private.v2_order_disputes where order_id=order_key);
 assert (select array_agg(event order by id)=array['opened','responded','reopened','responded','reopened','responded','accepted']
  from private.v2_order_dispute_events where order_id=order_key);
 assert (select status='arrived' from private.v2_orders where id=order_key);
end
$$;

rollback to savepoint whatsapp_order_support;
release savepoint whatsapp_order_support;
