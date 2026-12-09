-- Filter the complete catalogue before applying the existing lot cursor.
create function private.v2_search_catalogue(p_query text,p_after uuid,p_limit integer,p_grade text)
returns table(lot_id uuid,seller_id uuid,seller_name text,crop text,declared_grade text,
              harvest_date date,price_paise_per_kg integer,available_kg numeric,has_photo boolean)
language sql stable security definer set search_path='' as $$
 select l.id,s.id,s.display_name,l.crop,l.grade,l.harvest_date,l.price_paise_per_kg,
        l.available_kg,l.photo_path is not null
 from private.v2_lots l
 join private.v2_sellers s on s.id=l.seller_id
 where auth.uid() is not null and private.account_role() in ('farmer','customer')
   and l.published and l.available_kg>0
   and (p_grade is null or l.grade=p_grade)
   and (p_after is null or l.id>p_after)
   and strpos(lower(l.crop || ' ' || s.display_name),lower(left(btrim(coalesce(p_query,'')),100)))>0
 order by l.id
 limit least(100,greatest(1,coalesce(p_limit,50)))
$$;

create or replace function private.v2_search_catalogue(p_query text,p_after uuid,p_limit integer)
returns table(lot_id uuid,seller_id uuid,seller_name text,crop text,declared_grade text,
              harvest_date date,price_paise_per_kg integer,available_kg numeric,has_photo boolean)
language sql stable security definer set search_path='' as $$
 select * from private.v2_search_catalogue(p_query,p_after,p_limit,null)
$$;

create function public.v2_search_catalogue(p_query text,p_after uuid,p_limit integer,p_grade text)
returns table(lot_id uuid,seller_id uuid,seller_name text,crop text,declared_grade text,
              harvest_date date,price_paise_per_kg integer,available_kg numeric,has_photo boolean)
language sql stable security invoker set search_path='' as $$
 select * from private.v2_search_catalogue(p_query,p_after,p_limit,p_grade)
$$;
revoke all on function private.v2_search_catalogue(text,uuid,integer,text),
 public.v2_search_catalogue(text,uuid,integer,text) from public,anon,authenticated,service_role;
grant execute on function private.v2_search_catalogue(text,uuid,integer,text),
 public.v2_search_catalogue(text,uuid,integer,text) to authenticated;

notify pgrst, 'reload schema';
