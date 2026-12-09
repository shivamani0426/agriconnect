create index v2_order_events_order_idx on private.v2_order_events(order_id,id);

create or replace function private.v2_order_history(p_before timestamptz, p_after_id uuid, p_limit integer, p_order uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare
 u uuid:=auth.uid();
 account_kind text:=private.account_role();
begin
 if u is null or account_kind is null or account_kind not in ('farmer','customer') then
  raise exception 'Sign in required';
 end if;

 return coalesce((
  select jsonb_agg(jsonb_build_object(
   'id', page.id,
   'status', page.status,
   'seller_name', page.display_name,
   'address', case when page.status not in ('cancelled','delivered') then page.address end,
   'gross_paise', page.gross_paise,
   'farmer_paise', page.farmer_paise,
   'platform_paise', page.platform_paise,
   'payment_status', page.payment_status,
   'created_at', page.created_at,
   'events', coalesce((
    select jsonb_agg(jsonb_build_object('status',e.status,'created_at',e.created_at) order by e.id)
    from private.v2_order_events e where e.order_id=page.id
   ),'[]'::jsonb),
   'dispute', (select jsonb_build_object('category',d.category,'status',d.status,
     'details',d.details,'resolution',d.resolution)
     from private.v2_order_disputes d where d.order_id=page.id),
   'lines', (
    select jsonb_agg(jsonb_build_object(
      'id', l.id, 'crop', l.crop, 'grade', l.grade,
      'quantity_kg', l.quantity_kg, 'price_paise', l.price_paise,
      'gross_paise', l.gross_paise, 'stars', r.stars
     ) order by l.id)
    from private.v2_order_lines l
    left join private.v2_reviews r on r.line_id=l.id
    where l.order_id=page.id
   )
  ) order by page.created_at desc,page.id)
  from (
   select o.id,o.status,o.gross_paise,o.farmer_paise,o.platform_paise,o.payment_status,
          c.created_at,c.address,s.display_name
   from private.v2_orders o
   join private.v2_checkouts c on c.id=o.checkout_id
   join private.v2_sellers s on s.id=o.seller_id
   where ((account_kind='customer' and c.customer_id=u) or (account_kind='farmer' and s.owner_id=u))
     and (p_order is null or o.id=p_order)
     and (p_before is null or c.created_at<p_before
          or (c.created_at=p_before and (p_after_id is null or o.id>p_after_id)))
   order by c.created_at desc,o.id
   limit least(100,greatest(1,coalesce(p_limit,50)))
  ) page
 ),'[]'::jsonb);
end;
$$;
