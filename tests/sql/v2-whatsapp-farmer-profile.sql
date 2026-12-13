savepoint whatsapp_farmer_profile;

do $$
declare
 farmer constant text:='919000081198';
 farmer_id constant uuid:='08110000-0000-4000-8000-000000000198';
 new_seller_id uuid;
 reply jsonb;
 save_id text;
 india_today date:=(now() at time zone 'Asia/Kolkata')::date;
begin
 insert into auth.users(id,email) values(farmer_id,'whatsapp-profile@example.test');
 insert into public.profiles(id,display_name,account_role) values(farmer_id,'Test Farmer','farmer');
 insert into private.wa_links(user_id,phone) values(farmer_id,farmer);
 assert not has_function_privilege('authenticated','private.v2_wa_seller_profile(uuid,text,text,jsonb)','EXECUTE');
 reply:=pg_temp.wa_publish_message(farmer,'guide','HI');
 assert reply->'list' @> '[{"title":"Seller profile"}]'::jsonb;
 reply:=pg_temp.wa_publish_menu(farmer,'publish_start');
 assert (reply->>'body') like 'Type the farm name%' and (reply->>'body') not like '%https://%';
 reply:=pg_temp.wa_publish_message(farmer,'guide',repeat('X',101));
 assert (reply->>'body') like 'Enter a farm name%';
 reply:=pg_temp.wa_publish_message(farmer,'order','Buy Fresh Farm');
 assert split_part(reply->>'body',E'\n',2)='Buy Fresh Farm';
 assert not exists(select 1 from private.v2_sellers where owner_id=farmer_id);
 perform pg_temp.wa_publish_message(farmer,'button',reply->'buttons'->1->>'id');
 assert not exists(select 1 from private.v2_sellers where owner_id=farmer_id);

 perform pg_temp.wa_publish_menu(farmer,'farm_profile');
 reply:=pg_temp.wa_publish_message(farmer,'order','  Buy Fresh Farm  ');
 save_id:=reply->'buttons'->0->>'id';
 reply:=pg_temp.wa_publish_message(farmer,'button',save_id);
 assert (reply->>'body') like 'Farm name saved.%';
 select id into strict new_seller_id from private.v2_sellers where owner_id=farmer_id and display_name='Buy Fresh Farm';
 perform pg_temp.wa_publish_menu(farmer,'publish_start');
 reply:=pg_temp.wa_publish_message(farmer,'guide','First crop | 3 | 25 | A | '||india_today);
 perform pg_temp.wa_publish_message(farmer,'button',reply->'buttons'->0->>'id');
 assert exists(select 1 from private.v2_lots where crop='First crop' and seller_id=new_seller_id);

 perform pg_temp.wa_publish_message(farmer,'guide','HI');
 perform pg_temp.wa_publish_menu(farmer,'farm_profile');
 perform pg_temp.wa_publish_menu(farmer,'farm_profile_edit');
 reply:=pg_temp.wa_publish_message(farmer,'guide','Updated WhatsApp Name');
 update private.v2_sellers set display_name='Name saved on web' where id=new_seller_id;
 reply:=pg_temp.wa_publish_message(farmer,'button',reply->'buttons'->0->>'id');
 assert (reply->>'body') like 'The farm name changed.%Name saved on web';
 perform pg_temp.wa_publish_menu(farmer,'farm_profile_edit');
 reply:=pg_temp.wa_publish_message(farmer,'guide','Final Farm Name');
 reply:=pg_temp.wa_publish_message(farmer,'button',reply->'buttons'->0->>'id');
 assert (reply->>'body') like 'Farm name saved.%Final Farm Name';
 assert (select display_name='Final Farm Name' from private.v2_sellers where id=new_seller_id and owner_id=farmer_id);
end
$$;

rollback to savepoint whatsapp_farmer_profile;
release savepoint whatsapp_farmer_profile;
