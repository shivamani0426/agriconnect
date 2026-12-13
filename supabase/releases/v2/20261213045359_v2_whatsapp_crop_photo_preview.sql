create or replace function private.v2_wa_publish_preview(u uuid,lang text,cmd text,photo_message text default null)
returns jsonb language plpgsql set search_path='' as $$
declare
 draft jsonb;
 photo private.v2_wa_publish_photos%rowtype;
begin
 if u is distinct from auth.uid() or private.account_role() is distinct from 'farmer' then
  raise exception 'Farmer account required';
 end if;
 if photo_message is null then draft:=private.v2_wa_produce_details(cmd);
 else
  select j.* into photo from private.v2_wa_publish_photos j join private.v2_wa_state s on s.user_id=j.user_id
  where j.message_hash=photo_message and j.user_id=u and s.step='publish' and s.token=j.draft_token
    and s.link_at=j.link_at and s.expires_at>clock_timestamp()
    and j.expires_at>clock_timestamp()+interval '11 minutes'
    and exists(select 1 from storage.objects where bucket_id='v2-produce-photos' and name=j.path);
  if not found then raise exception 'Photo draft unavailable'; end if;
  draft:=photo.details||jsonb_build_object('photo',photo.path,'photo_message',photo.message_hash);
 end if;
 if draft is null then return private.v2_wa_publish_prompt(u,lang,'invalid'); end if;
 return private.v2_wa_reply(u,lang,private.v2_wa_publish_text(lang,'preview')||E'\n'||
  (draft->>'crop')||' · '||(draft->>'kg')||' kg · ₹'||((draft->>'price')::numeric/100)::text||'/kg · '||
  (draft->>'grade')||' · '||(draft->>'date')||
  case when photo_message is null then '' else E'\n'||private.v2_wa_publish_text(lang,'with_photo') end,
  jsonb_build_array(
   jsonb_build_object('label',private.v2_wa_publish_text(lang,'start'),'act','publish_confirm','request',gen_random_uuid())||draft,
   private.v2_wa_action(lang,'back','publish_start')),'buttons')
  ||case when photo.path~'\.(jpg|png)$' then jsonb_build_object('photo_draft',photo_message) else '{}'::jsonb end;
end;
$$;

create function private.v2_wa_draft_photo(p_phone text,p_message text)
returns text language sql stable security definer set search_path='' as $$
 select j.path from private.v2_wa_publish_photos j
 join private.wa_links w on w.user_id=j.user_id and w.linked_at=j.link_at
 join public.profiles p on p.id=w.user_id and p.account_role='farmer'
 join private.v2_wa_state s on s.user_id=w.user_id and s.link_at=w.linked_at
 where w.phone=p_phone and j.message_hash=p_message and j.expires_at>clock_timestamp()
  and j.path~'\.(jpg|png)$' and s.expires_at>clock_timestamp() and s.action_mode='buttons'
  and s.actions->0->>'act'='publish_confirm' and s.actions->0->>'photo_message'=p_message
  and s.actions->0->>'photo'=j.path
$$;

create function public.v2_wa_draft_photo(p_phone text,p_message text)
returns text language sql security invoker set search_path='' as $$
 select private.v2_wa_draft_photo(p_phone,p_message)
$$;

revoke all on function private.v2_wa_draft_photo(text,text), public.v2_wa_draft_photo(text,text)
 from public,anon,authenticated,service_role;
grant execute on function private.v2_wa_draft_photo(text,text), public.v2_wa_draft_photo(text,text) to service_role;
notify pgrst, 'reload schema';
