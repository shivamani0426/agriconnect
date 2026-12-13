import { createHandler } from './handler.mjs';
import {resolveSender,graphBase} from './config.mjs';
import { classifyResponse, relayWithRetry } from './relay.mjs';
import {createRelay,authorizeWorker} from './transport.mjs';
import {drainInvites,inviteConfig} from './invite.mjs';
import {createMedia} from './media.mjs';
import {createDirectPhotos} from './direct-photos.mjs';
declare const EdgeRuntime: {waitUntil(promise:Promise<unknown>):void} | undefined;
// Release default: direct farmer marketplace. An explicit false remains a rollback override.
const env=(name:string)=>name==='WA_DIRECT_MARKET_ENABLED'?(Deno.env.get(name)??'true'):name==='WA_DIRECT_INVITE_ENABLED'?'false':Deno.env.get(name);
function dbHeaders(){
 let secret:string|undefined;try{const keys=JSON.parse(env('SUPABASE_SECRET_KEYS')??'{}');secret=typeof keys.default==='string'?keys.default:undefined;}catch{/* use legacy key */}
 if(secret)return {'apikey':secret,'Content-Type':'application/json'};
 const legacy=env('SUPABASE_SERVICE_ROLE_KEY');if(!legacy)throw new Error('DB credential unavailable');
 return {'apikey':legacy,'Authorization':'Bearer '+legacy,'Content-Type':'application/json'};
}
const table=()=>env('SUPABASE_URL')+'/rest/v1/whatsapp_webhook_receipts';
const legacyHandler=createHandler({
 env,
 guide:async(phone:string,command:string,button:boolean)=>{
  const r=await fetch(env('SUPABASE_URL')+'/rest/v1/rpc/wa_guide',{method:'POST',headers:dbHeaders(),body:JSON.stringify({p_phone:phone,p_text:command,p_button:button}),signal:AbortSignal.timeout(8000)});
  if(!r.ok)throw new Error('Guided command failed');const reply=await r.json();if(typeof reply?.body!=='string'||reply.body.length>4096)throw new Error('Invalid guided reply');return reply;
 },
 managerCommand:async(phone:string,command:string)=>{
  const r=await fetch(env('SUPABASE_URL')+'/rest/v1/rpc/wa_manager_command',{method:'POST',headers:dbHeaders(),body:JSON.stringify({p_phone:phone,p_command:command}),signal:AbortSignal.timeout(8000)});
  if(!r.ok)throw new Error('Manager command failed');const reply=await r.json();if(typeof reply!=='string'||reply.length>4096)throw new Error('Invalid manager reply');return reply;
 },
 harvestCommand:async(phone:string,command:string)=>{
  const r=await fetch(env('SUPABASE_URL')+'/rest/v1/rpc/wa_harvest_command',{method:'POST',headers:dbHeaders(),body:JSON.stringify({p_phone:phone,p_command:command}),signal:AbortSignal.timeout(8000)});
  if(!r.ok)throw new Error('Harvest command failed');const reply=await r.json();if(typeof reply!=='string'||reply.length>4096)throw new Error('Invalid harvest reply');return reply;
 },
 orderCommand:async(phone:string,command:string)=>{
  const r=await fetch(env('SUPABASE_URL')+'/rest/v1/rpc/wa_order_command',{method:'POST',headers:dbHeaders(),body:JSON.stringify({p_phone:phone,p_command:command}),signal:AbortSignal.timeout(8000)});
  if(!r.ok)throw new Error('Order command failed');const reply=await r.json();if(typeof reply!=='string'||reply.length>4096)throw new Error('Invalid order reply');return reply;
 },
 redeem:async(phone:string,code:string)=>{
  const r=await fetch(env('SUPABASE_URL')+'/rest/v1/rpc/wa_redeem',{method:'POST',headers:dbHeaders(),body:JSON.stringify({p_phone:phone,p_code:code}),signal:AbortSignal.timeout(5000)});
  if(!r.ok)throw new Error('Link redemption failed');return await r.json();
 },
 claim:async (id:string)=>{
  const r=await fetch(table()+'?on_conflict=message_hash',{method:'POST',headers:{...dbHeaders(),Prefer:'resolution=ignore-duplicates,return=representation'},body:JSON.stringify({message_hash:id}),signal:AbortSignal.timeout(5000)});
  if(!r.ok)throw new Error('Receipt claim failed');const rows=await r.json();return Array.isArray(rows)&&rows.length===1;
 },
 finish:async(id:string,status:string)=>{
  const r=await fetch(table()+'?message_hash=eq.'+id,{method:'PATCH',headers:dbHeaders(),body:JSON.stringify({status}),signal:AbortSignal.timeout(5000)});
  if(!r.ok)throw new Error('Receipt update failed');
 },
 send:async(to:string,reply:string|{body:string,buttons?:{id:string,title:string}[]})=>{
  const token=env('WA_ACCESS_TOKEN'),sender=resolveSender(env);if(!token||!sender)return false;
  const body=typeof reply==='string'?reply:reply.body;
  const buttons=typeof reply==='string'?undefined:reply.buttons;
  if(buttons&&(!Array.isArray(buttons)||buttons.length<1||buttons.length>3||body.length>1024||buttons.some(b=>!/^ac_(confirm|cancel):[0-9a-f-]{36}$/.test(b.id)||b.title.length>20)))throw new Error('Invalid interactive response');
  const message=buttons?{type:'interactive',interactive:{type:'button',body:{text:body},action:{buttons:buttons.map(b=>({type:'reply',reply:b}))}}}:{type:'text',text:{preview_url:false,body}};
  const result=await relayWithRetry(async()=>{
  const r=await fetch(graphBase+sender.phoneId+'/messages',{method:'POST',headers:{Authorization:'Bearer '+token,'Content-Type':'application/json'},body:JSON.stringify({messaging_product:'whatsapp',recipient_type:'individual',to,...message}),signal:AbortSignal.timeout(8000)});
  if(!r.ok){let code:number|undefined;let subcode:number|undefined;try{const e=(await r.json()).error;if(Number.isInteger(e?.code))code=e.code;if(Number.isInteger(e?.error_subcode))subcode=e.error_subcode;}catch{/* never log raw provider response */}console.warn('WhatsApp Graph reply rejected',r.status,'code',code??'unknown','subcode',subcode??'unknown');return {state:classifyResponse(r.status,code)};}return {state:'accepted'};
  },{report:event=>console.warn(event)});
  return result?.state==='accepted';
 },
 report:(event:string)=>console.warn(event)
});

async function rpc(name:string,body:Record<string,unknown>){
 const r=await fetch(env('SUPABASE_URL')+'/rest/v1/rpc/'+name,{method:'POST',headers:dbHeaders(),body:JSON.stringify(body),signal:AbortSignal.timeout(10000)});
 if(!r.ok)throw new Error('Relay database operation failed');
 const data=await r.text();return data?JSON.parse(data):null;
}
async function signProducePhoto(path:unknown){
 if(typeof path!=='string'||!(/^[0-9a-f-]{36}\/[0-9a-f-]{36}\.(jpg|png)$/.test(path)))return null;
 const root=new URL(env('SUPABASE_URL')!);
 if(root.protocol!=='https:')return null;
 const object='/object/sign/v2-produce-photos/'+path;
 const r=await fetch(root.origin+'/storage/v1'+object,{method:'POST',headers:dbHeaders(),body:JSON.stringify({expiresIn:120}),signal:AbortSignal.timeout(5000),redirect:'error'});
 if(r.status>=500)throw new Error('Photo signing temporarily unavailable');
 if(!r.ok)return null;
 const data=await r.json();if(typeof data?.signedURL!=='string')return null;
 const signed=new URL('/storage/v1'+data.signedURL,root.origin);
 if(signed.origin!==root.origin||signed.pathname!=='/storage/v1'+object||!signed.searchParams.get('token'))return null;
 return signed.href;
}
async function resolvePhoto(phone:string,lot:string){
 if(!/^[0-9a-f-]{36}$/.test(lot))return null;
 return signProducePhoto(await rpc('v2_wa_photo',{p_phone:phone,p_lot:lot}));
}
async function resolveDraftPhoto(phone:string,draft:string){
 if(!/^[a-f0-9]{64}$/.test(draft))return null;
 return signProducePhoto(await rpc('v2_wa_draft_photo',{p_phone:phone,p_message:draft}));
}
const relay=createRelay({env,rpc,resolvePhoto,resolveDraftPhoto,report:(event:string)=>console.info(event)});
async function defer(task:Promise<unknown>){
 if(typeof EdgeRuntime!=='undefined')EdgeRuntime.waitUntil(task);else await task;
}
async function dispatch(phone:string,id:string){
 await defer((async()=>{
   await relay.process(phone,id);
   for(let i=0;i<3;i++){if(!await relay.process(phone))break;}
 })().catch(()=>console.warn('wa_relay_worker_failed')));
}
const media=createMedia({env,rpc,dbHeaders,dispatch,defer,report:(event:string)=>console.warn(event)});
const directPhotos=createDirectPhotos({env,rpc,dbHeaders,dispatch,defer,report:(event:string)=>console.warn(event)});
const relayHandler=createHandler({env,prepare:relay.prepare,statusCallback:relay.statusCallback,dispatch,report:(event:string)=>console.warn(event)});
const advancedHandler=createHandler({env,prepare:({id,phone,route,command}: {id:string,phone:string,route:string,command:string})=>rpc('wa_advanced_prepare',{p_id:id,p_phone:phone,p_route:route,p_command:command}),statusCallback:relay.statusCallback,media:media.start,dispatch,report:(event:string)=>console.warn(event)});
const directHandler=createHandler({env,preservePreparedText:true,prepare:({id,phone,route,command}: {id:string,phone:string,route:string,command:string})=>rpc('v2_wa_prepare',{p_id:id,p_phone:phone,p_route:route,p_command:command}),statusCallback:relay.statusCallback,media:directPhotos.start,dispatch,report:(event:string)=>console.warn(event)});
const json=(body:unknown,status=200)=>Response.json(body,{status,headers:{'Cache-Control':'no-store'}});
Deno.serve(async req=>{
 const path=new URL(req.url).pathname;
 const enabled=env('WA_RELAY_V2_ENABLED')==='true';
 if(path.endsWith('/relay')||path.endsWith('/health')){
  if(req.method!=='POST')return json({error:'Method not allowed'},405);
  if(!await authorizeWorker(env,req.headers.get('authorization')))return json({error:'Forbidden'},403);
  if(!enabled)return json({enabled:false},503);
  try{
   const advanced=env('WA_ADVANCED_ENABLED')==='true';
   if(path.endsWith('/health'))return json({...await relay.health(),direct_market_enabled:env('WA_DIRECT_MARKET_ENABLED')==='true',direct_invite_configured:Boolean(inviteConfig(env)),advanced_enabled:advanced,voice_configured:advanced&&media.voiceConfigured(),photo_enabled:advanced&&env('WA_PHOTO_ENABLED')==='true'});
   const result=await relay.drain();
   if(env('WA_DIRECT_MARKET_ENABLED')==='true'){await rpc('v2_wa_cleanup',{});await drainInvites({env,rpc,report:(event:string)=>console.info(event)});}
   await defer(directPhotos.cleanup().catch(()=>console.warn('wa_publish_photo_cleanup_failed')));
   if(advanced)await defer(media.cleanup().catch(()=>console.warn('wa_media_cleanup_failed')));
   return json(result);
  }
  catch{return json({error:'Relay unavailable'},503);}
 }
 return enabled?(env('WA_DIRECT_MARKET_ENABLED')==='true'?directHandler(req):env('WA_ADVANCED_ENABLED')==='true'?advancedHandler(req):relayHandler(req)):legacyHandler(req);
});
