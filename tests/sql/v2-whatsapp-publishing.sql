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

create function pg_temp.wa_publish_menu(phone text,action text)
returns jsonb language plpgsql as $$
declare
 token uuid;
 action_index bigint;
begin
 select s.token,i into strict token,action_index
 from private.wa_links l join private.v2_wa_state s on s.user_id=l.user_id
 cross join lateral jsonb_array_elements(s.actions) with ordinality actions(a,i)
 where l.phone=wa_publish_menu.phone and a->>'act'=action;
 return pg_temp.wa_publish_message(phone,'list','ac_menu:'||token||':'||action_index);
end;
$$;

do $$
declare
 farmer constant text:='919000081102';
 buyer constant text:='919000081100';
 caption text:='Turnips | 2.5 | 35.50 | B | '||current_date;
 photo_id constant text:=repeat('1',64);
 abandoned_id constant text:=repeat('2',64);
 draft jsonb;
 claim jsonb;
 abandoned jsonb;
 confirm_id text;
 successes integer;
begin
 assert not has_function_privilege('authenticated','public.v2_wa_claim_publish_photo(text,text,text,text)','EXECUTE');
 assert has_function_privilege('service_role','public.v2_wa_claim_publish_photo(text,text,text,text)','EXECUTE');
 assert not has_table_privilege('authenticated','private.v2_wa_publish_photos','SELECT');
 assert private.v2_wa_produce_details('Parsnip | 1 | 2 | A | 2026-02-30') is null;
 assert private.v2_wa_produce_details('Parsnip | 1 | 2 | A | '||(current_date+1)) is null;
 assert private.v2_wa_produce_details('Parsnip | 1 | 21474836.48 | A | '||current_date) is null;

 perform pg_temp.wa_publish_message(buyer,'guide','HI');
 assert public.v2_wa_claim_publish_photo(photo_id,buyer,'png',caption)->>'state'='unavailable';
 assert not exists(select 1 from private.v2_lots where crop='Turnips');

 perform pg_temp.wa_publish_message(farmer,'guide','HI');
 assert pg_temp.wa_publish_menu(farmer,'publish_start')->>'body' like 'Send crop%';
 draft:=pg_temp.wa_publish_message(farmer,'guide','Bok choy | 1 | 25 | A | '||current_date);
 confirm_id:=draft->'buttons'->0->>'id';
 assert confirm_id is not null and not exists(select 1 from private.v2_lots where crop='Bok choy');
 perform pg_temp.wa_publish_message(farmer,'guide',confirm_id);
 perform pg_temp.wa_publish_message(farmer,'button',confirm_id);
 assert not exists(select 1 from private.v2_lots where crop='Bok choy'),'Stale or typed confirmation published stock';

 perform pg_temp.wa_publish_message(farmer,'guide','publish');
 draft:=pg_temp.wa_publish_message(farmer,'guide','Bok choy | 1 | 25 | A | '||current_date);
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
 assert public.v2_wa_prepare(photo_id,farmer,'publish_photo','');
 assert not public.v2_wa_prepare(photo_id,farmer,'publish_photo','');
 assert not exists(select 1 from private.v2_lots where crop='Turnips');
 select o.reply into strict draft from private.wa_relay_outbox o where o.message_hash=photo_id;
 assert draft->>'body' like '%Photo attached.%';
 assert pg_temp.wa_publish_message(farmer,'button',draft->'buttons'->0->>'id')->>'body' like 'Produce published%';
 assert (select count(*)=1 from private.v2_lots where crop='Turnips' and total_kg=2.5
  and price_paise_per_kg=3550 and photo_path=claim->>'path');
 assert not exists(select 1 from private.v2_wa_publish_photos where message_hash=photo_id);

 perform pg_temp.wa_publish_message(farmer,'guide','publish');
 abandoned:=public.v2_wa_claim_publish_photo(abandoned_id,farmer,'png',caption);
 assert abandoned->>'state'='claimed';
 perform pg_temp.wa_publish_message(farmer,'guide','HI');
 assert not public.v2_wa_publish_photo_permitted(abandoned_id,farmer),'Leaving the draft must invalidate photo processing';
 update private.v2_wa_publish_photos set expires_at=now()-interval '1 minute' where message_hash=abandoned_id;
 assert (abandoned->>'path')=any(public.v2_wa_expired_publish_photos());
 assert not ((claim->>'path')=any(public.v2_wa_expired_publish_photos())),'Published photo must never be cleaned';
end
$$;
