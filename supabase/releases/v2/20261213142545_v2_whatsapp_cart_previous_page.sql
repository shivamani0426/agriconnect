create or replace function private.v2_wa_cart_view(u uuid,lang text,cart jsonb,page_offset integer default 0,changed boolean default false)
returns jsonb language plpgsql set search_path='' as $$
declare
 lines jsonb:=cart->'lines';
 stale boolean:=private.v2_wa_cart_has_issue(cart);
 subtotal numeric;
 -- Keep room for both page controls, checkout, and the main menu.
 page_size constant integer:=3;
 item_count integer:=jsonb_array_length(lines);
 shown integer:=0;
 item jsonb;
 issue text;
 body text:=private.v2_wa_phrase(lang,'cart');
 options jsonb:='[]';
begin
 if changed then body:=private.v2_wa_market_text(lang,'changed')||E'\n'||body; end if;
 if item_count=0 then
  return private.v2_wa_reply(u,lang,body||E'\n'||private.v2_wa_cart_text(lang,'empty'),
   jsonb_build_array(private.v2_wa_action(lang,'browse','browse'),private.v2_wa_action(lang,'home','menu')));
 end if;
 page_offset:=least(greatest(0,coalesce(page_offset,0)),((item_count-1)/page_size)*page_size);
 if stale then body:=body||E'\n'||private.v2_wa_cart_text(lang,'fix'); end if;
 for item in select value from jsonb_array_elements(lines) with ordinality v(value,i)
  order by i offset page_offset limit page_size
 loop
  issue:=private.v2_wa_cart_issue(item);
  body:=body||E'\n'||left(item->>'crop',25)||' · '||left(item->>'seller_name',20)||' · '
   ||trim_scale((item->>'quantity_kg')::numeric)||' kg · ₹'
   ||to_char(round((item->>'quantity_kg')::numeric*(item->>'quoted_price')::numeric)/100,'FM99999999999999990.00');
  if issue is not null then
   body:=body||' · '||format(private.v2_wa_cart_text(lang,issue),trim_scale((item->>'available_kg')::numeric));
  end if;
  options:=options||jsonb_build_array(jsonb_build_object(
   'label',left(item->>'crop',12)||' · '||left(item->>'seller_name',9),'act','cartitem','lot',item->'lot_id'));
  shown:=shown+1;
 end loop;
 select sum(round((v->>'quantity_kg')::numeric*(v->>'quoted_price')::numeric)) into subtotal
 from jsonb_array_elements(lines) v;
 body:=body||E'\n'||private.v2_wa_phrase(lang,'subtotal')||' · ₹'
  ||to_char(subtotal/100,'FM99999999999999990.00')||' · '||item_count||' '||private.v2_wa_phrase(lang,'items');
 if page_offset+shown<item_count then
  options:=options||jsonb_build_array(private.v2_wa_action(lang,'nextpage','cart',jsonb_build_object('offset',page_offset+page_size)));
 end if;
 if not stale then options:=options||jsonb_build_array(private.v2_wa_action(lang,'checkout','address')); end if;
 if page_offset>0 then
  options:=options||jsonb_build_array(jsonb_build_object('label',private.v2_wa_market_text(lang,'previous_page'),
   'act','cart','offset',page_offset-page_size));
 end if;
 return private.v2_wa_reply(u,lang,body,options||jsonb_build_array(private.v2_wa_action(lang,'home','menu')));
end
$$;
