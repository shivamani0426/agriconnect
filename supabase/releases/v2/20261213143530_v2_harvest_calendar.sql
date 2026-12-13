create or replace function private.v2_publish_lot(p_crop text,p_grade text,p_date date,p_price integer,p_quantity numeric,p_request uuid,p_photo text default null) returns uuid
language plpgsql security definer set search_path='' set timezone='Asia/Kolkata' as $$
declare u uuid:=auth.uid();sid uuid;lid uuid;prior private.v2_lots%rowtype;
begin
 if u is null or private.account_role() is distinct from 'farmer' then raise exception 'Farmer account required';end if;
 select id into sid from private.v2_sellers where owner_id=u for update;
 if sid is null then raise exception 'Register public seller name first';end if;
 if p_request is null or p_crop is null or length(btrim(p_crop)) not between 1 and 100 or p_grade is null or p_grade not in ('A','B','C') or p_date is null or p_date>current_date or p_price is null or p_price<=0 or p_quantity is null or p_quantity::text in ('NaN','Infinity','-Infinity') or p_quantity<0.001 or p_quantity>10000 or p_quantity<>round(p_quantity,3) then raise exception 'Invalid produce details';end if;
 select * into prior from private.v2_lots where seller_id=sid and request_id=p_request;
 if found then
  if prior.crop<>btrim(p_crop) or prior.grade<>p_grade or prior.harvest_date<>p_date or prior.original_price_paise_per_kg<>p_price or prior.total_kg<>p_quantity or prior.photo_path is distinct from p_photo then raise exception 'Publication request conflicts with existing listing';end if;
  return prior.id;
 end if;
 if p_photo is not null and (p_photo !~ ('^'||sid::text||'/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|png|webp)$') or not exists(select 1 from storage.objects where bucket_id='v2-produce-photos' and name=p_photo)) then raise exception 'Photo unavailable';end if;
 insert into private.v2_lots(seller_id,request_id,original_price_paise_per_kg,crop,grade,harvest_date,price_paise_per_kg,total_kg,available_kg,photo_path)
 values(sid,p_request,p_price,btrim(p_crop),p_grade,p_date,p_price,p_quantity,p_quantity,p_photo) returning id into lid;
 return lid;
end $$;

create or replace function private.v2_wa_produce_details(caption text)
returns jsonb language plpgsql stable set search_path='' set timezone='Asia/Kolkata' as $$
declare parts text[]; harvest date; kg numeric; paise integer;
begin
 parts:=regexp_split_to_array(btrim(caption),'[[:blank:]]*[|][[:blank:]]*');
 if array_length(parts,1) is distinct from 5
    or parts[1] !~ '^[^[:cntrl:]]{1,100}$'
    or parts[2] !~ '^[0-9]{1,5}([.][0-9]{1,3})?$'
    or parts[3] !~ '^[0-9]{1,8}([.][0-9]{1,2})?$'
    or upper(parts[4]) not in ('A','B','C')
    or parts[5] !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return null; end if;
 kg:=parts[2]::numeric;
 if kg not between 0.001 and 10000 or parts[3]::numeric not between 0.01 and 21474836.47 then return null; end if;
 paise:=(parts[3]::numeric*100)::integer;
 begin harvest:=parts[5]::date; exception when datetime_field_overflow or invalid_datetime_format then return null; end;
 if harvest>current_date then return null; end if;
 return jsonb_build_object('crop',parts[1],'grade',upper(parts[4]),'date',harvest,'kg',kg,'price',paise);
end
$$;

create or replace function private.v2_wa_publish_prompt(u uuid,lang text,problem text default null)
returns jsonb language sql set search_path='' set timezone='Asia/Kolkata' as $$
 select private.v2_wa_reply(u,lang,
  coalesce(private.v2_wa_publish_text(lang,problem)||E'\n','')||
  private.v2_wa_publish_text(lang,'prompt')||' '||current_date::text||E'\n'||private.v2_wa_publish_text(lang,'photo'),
  jsonb_build_array(private.v2_wa_action(lang,'home','menu')),'list',null,'publish')
$$;
