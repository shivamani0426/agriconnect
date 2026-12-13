-- Save only if the farmer is still looking at the current price and visibility.
create function private.v2_save_listing(p_id uuid,p_price integer,p_published boolean,p_old_price integer,p_old_published boolean)
returns boolean language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or private.account_role() is distinct from 'farmer' then raise exception 'Farmer account required';end if;
 if p_price is null or p_price<=0 or p_published is null then raise exception 'Invalid listing settings';end if;
 update private.v2_lots l set price_paise_per_kg=p_price,published=p_published
 where l.id=p_id and l.price_paise_per_kg=p_old_price and l.published=p_old_published
 and exists(select 1 from private.v2_sellers s where s.id=l.seller_id and s.owner_id=auth.uid());
 return found;
end $$;

create function public.v2_save_listing(p_id uuid,p_price integer,p_published boolean,p_old_price integer,p_old_published boolean)
returns boolean language sql security invoker set search_path='' as $$
 select private.v2_save_listing(p_id,p_price,p_published,p_old_price,p_old_published)
$$;
revoke all on function private.v2_save_listing(uuid,integer,boolean,integer,boolean),public.v2_save_listing(uuid,integer,boolean,integer,boolean) from public,anon,authenticated;
grant execute on function private.v2_save_listing(uuid,integer,boolean,integer,boolean),public.v2_save_listing(uuid,integer,boolean,integer,boolean) to authenticated;
