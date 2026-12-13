create or replace function private.v2_wa_issue(u uuid,lang text,role_name text,act text,action jsonb)
returns jsonb language plpgsql set search_path='' as $$
declare
 oid uuid:=(action->>'order')::uuid;
 route_data jsonb:=jsonb_build_object('order',oid);
 order_back jsonb:=private.v2_wa_action(lang,'back','order',route_data);
 issue_back jsonb:=private.v2_wa_action(lang,'back','issue',route_data);
 cancel_action jsonb:=jsonb_build_object('label',private.v2_wa_issue_text(lang,'cancel'),'act','issue')||route_data;
 order_info jsonb;
 dispute jsonb;
 status text;
 can_report boolean;
 kind text:=action->>'kind';
 message text:=btrim(action->>'message');
 category text:=action->>'category';
 body text;
 options jsonb:='[]';
 item text;
begin
 if u is null or u is distinct from auth.uid() or role_name is distinct from private.account_role() then
  raise exception 'Order unavailable';
 end if;
 order_info:=private.v2_order_history(null,null,1,oid)->0;
 if oid is null or order_info is null then raise exception 'Order unavailable'; end if;
 dispute:=order_info->'dispute';
 status:=dispute->>'status';
 can_report:=role_name='customer' and status is null and order_info->>'status' in ('dispatched','arrived','delivered');
 if act in ('issue_write','issue_input','issue_send') then
  if not coalesce((kind='new' and can_report and category in ('not_received','wrong_items','quality','other'))
   or (kind='response' and role_name='farmer' and status='open'),false) then raise exception 'Order issue changed'; end if;
  route_data:=route_data||jsonb_build_object('kind',kind,'category',category);
  if act='issue_send' then
   if kind='new' then perform private.v2_open_order_dispute(oid,category,message);
   else perform private.v2_respond_order_dispute(oid,message); end if;
  elsif act='issue_input' and length(message) between 5 and (case when kind='new' then 500 else 300 end) then
   return private.v2_wa_reply(u,lang,private.v2_wa_issue_text(lang,'preview')||E'\n'||message,
    jsonb_build_array(jsonb_build_object('label',private.v2_wa_issue_text(lang,'send'),'act','issue_send','message',message)||route_data,
     cancel_action),'buttons');
  else
   return private.v2_wa_reply(u,lang,private.v2_wa_issue_text(lang,kind),jsonb_build_array(issue_back),
    'list',null,'order_issue_text',route_data);
  end if;
 elsif act in ('issue_decide','issue_apply') then
  if role_name<>'customer' then raise exception 'Order issue changed'; end if;
  if status is distinct from 'responded' or action->>'response' is distinct from dispute->>'resolution' then
   act:='issue_changed';
  elsif act='issue_apply' then
   begin
    perform private.v2_decide_order_response(oid,(action->>'accept')::boolean,action->>'response');
   exception when raise_exception then
    if sqlerrm<>'The farmer’s response has changed. Refresh this order.' then raise; end if;
    act:='issue_changed';
   end;
  else
   body:=private.v2_wa_issue_text(lang,case when (action->>'accept')::boolean then 'accept' else 'reopen' end);
   return private.v2_wa_reply(u,lang,body||'?',jsonb_build_array(
    jsonb_build_object('label',private.v2_wa_issue_text(lang,'confirm'),'act','issue_apply',
     'order',oid,'accept',action->'accept','response',action->'response'),cancel_action),'buttons');
  end if;
 end if;
 if act in ('issue_send','issue_apply','issue_changed') then
  dispute:=(private.v2_order_history(null,null,1,oid)->0)->'dispute';
  status:=dispute->>'status';
 end if;
 if status is null then
  if not can_report then raise exception 'Order unavailable for dispute'; end if;
  foreach item in array array['not_received','wrong_items','quality','other'] loop
   options:=options||jsonb_build_array(jsonb_build_object('label',private.v2_wa_issue_text(lang,item),
    'act','issue_write','kind','new','category',item,'order',oid));
  end loop;
  return private.v2_wa_reply(u,lang,private.v2_wa_issue_text(lang,'category'),options||jsonb_build_array(order_back));
 end if;
 body:=case when act='issue_changed' then private.v2_wa_phrase(lang,'expired')||E'\n' else '' end
  ||private.v2_wa_issue_text(lang,'title')||' · #'||left(oid::text,8)||E'\n'
  ||private.v2_wa_issue_text(lang,status)||E'\n'||private.v2_wa_issue_text(lang,dispute->>'category')
  ||E'\n'||(dispute->>'details')
  ||coalesce(E'\n'||private.v2_wa_issue_text(lang,'farmer_response')||': '||(dispute->>'resolution'),'');
 if role_name='farmer' and status='open' then
  options:=jsonb_build_array(jsonb_build_object('label',private.v2_wa_issue_text(lang,'respond'),'act','issue_write','kind','response','order',oid));
 elsif role_name='customer' and status='responded' then
  options:=jsonb_build_array(
   jsonb_build_object('label',private.v2_wa_issue_text(lang,'accept'),'act','issue_decide','accept',true,'order',oid,'response',dispute->'resolution'),
   jsonb_build_object('label',private.v2_wa_issue_text(lang,'reopen'),'act','issue_decide','accept',false,'order',oid,'response',dispute->'resolution'));
 end if;
 return private.v2_wa_reply(u,lang,body,options||jsonb_build_array(order_back));
end
$$;
