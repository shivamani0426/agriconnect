import {resolveSender,graphBase} from './config.mjs';
import {allowedRecipients} from './transport.mjs';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
export function inviteConfig(env){
 const name=env('WA_DIRECT_INVITE_TEMPLATE'),language=env('WA_DIRECT_INVITE_LANGUAGE')??'en_US',sender=resolveSender(env);
 if(env('WA_DIRECT_MARKET_ENABLED')!=='true'||env('WA_DIRECT_INVITE_ENABLED')!=='true'||env('WA_RELAY_V2_ENABLED')!=='true'||env('WA_TEST_REPLIES_ENABLED')!=='true'||!sender||!env('WA_ACCESS_TOKEN')||!name||!(/^[a-z0-9_]{1,100}$/.test(name))||!(/^[a-z]{2}(?:_[A-Z]{2})?$/.test(language)))return null;
 return {name,language,sender};
}
export function invitationPayload(to,code,config){
 if(!uuid.test(code)||!(/^[1-9][0-9]{6,14}$/.test(to)))throw Error('Invalid invitation');
 return {messaging_product:'whatsapp',to,type:'template',template:{name:config.name,language:{code:config.language},components:[{type:'button',sub_type:'quick_reply',index:'0',parameters:[{type:'payload',payload:'LINK '+code}]}]}};
}
export async function drainInvites({env,rpc,fetcher=fetch,report=()=>{}}){
 await rpc('v2_wa_invite_cleanup',{});
 const config=inviteConfig(env);if(!config)return {enabled:false,attempted:0};
 let attempted=0;
 for(const phone of allowedRecipients(env).slice(0,5)){
  try{
   const q=await rpc('v2_wa_invite_take',{p_phone:phone});if(!q)continue;
   attempted++;
   let state='rejected';const current=inviteConfig(env);
   if(current&&current.sender.phoneId===config.sender.phoneId&&current.sender.wabaId===config.sender.wabaId&&current.name===config.name&&current.language===config.language&&allowedRecipients(env).includes(phone)){
    try{
     const r=await fetcher(graphBase+config.sender.phoneId+'/messages',{method:'POST',headers:{Authorization:'Bearer '+env('WA_ACCESS_TOKEN'),'Content-Type':'application/json'},body:JSON.stringify(invitationPayload(phone,q.code,config)),signal:AbortSignal.timeout(8000),redirect:'error'});
     let body;try{body=await r.json()}catch{}
     state=r.ok?(typeof body?.messages?.[0]?.id==='string'&&body.messages[0].id.startsWith('wamid.')?'accepted':'unknown'):(r.status===408||r.status>=500?'unknown':'rejected');
    }catch{state='unknown'}
   }
   await rpc('v2_wa_invite_finish',{p_id:q.id,p_state:state});
   report('wa_direct_invite_'+state);
  }catch{report('wa_direct_invite_worker_failed')}
 }
 return {enabled:true,attempted};
}
