import { resolveSender } from './config.mjs';
import { downloadMedia } from './media.mjs';
import { allowedRecipients } from './transport.mjs';

const extensions={'image/jpeg':'jpg','image/png':'png','image/webp':'webp'};
const uuid='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const storedPath=new RegExp('^'+uuid+'/'+uuid+'[.](jpg|png|webp)$');

export function createDirectPhotos({env,rpc,dbHeaders,dispatch,defer,fetcher=fetch,readMedia=downloadMedia,report=()=>{}}){
 function enabled(phone){
  return env('WA_DIRECT_MARKET_ENABLED')==='true'&&env('WA_RELAY_V2_ENABLED')==='true'&&
   env('WA_TEST_REPLIES_ENABLED')==='true'&&env('WA_DIRECT_PHOTO_PUBLISH_ENABLED')!=='false'&&
   allowedRecipients(env).includes(phone);
 }
 const bucket=()=>new URL('/storage/v1/object/v2-produce-photos',env('SUPABASE_URL')).href;
 async function reply(id,phone,route){
  if(!enabled(phone))return;
  await rpc('v2_wa_prepare',{p_id:id,p_phone:phone,p_route:route,p_command:''});
  await dispatch(phone,id);
 }
 async function start({id,phone,kind,media}){
  const sender=resolveSender(env);
  if(kind!=='image'||!sender||!enabled(phone))return;
  const mime=media?.mime_type;
  const caption=typeof media?.caption==='string'?media.caption.trim():'';
  if(typeof mime!=='string'||!Object.hasOwn(extensions,mime)||!(/^[0-9]{1,32}$/.test(media?.id??''))||caption.length>512){
   await reply(id,phone,'publish_photo_help');
   return;
  }
  const ext=extensions[mime];
  const job=await rpc('v2_wa_claim_publish_photo',{p_id:id,p_phone:phone,p_ext:ext,p_caption:caption});
  if(job?.state==='duplicate'){await dispatch(phone,id);return;}
  if(job?.state==='invalid'){await reply(id,phone,'publish_photo_help');return;}
  if(job?.state!=='claimed')return;

  await defer((async()=>{
   try{
    const permitted=()=>enabled(phone)&&rpc('v2_wa_publish_photo_permitted',{p_id:id,p_phone:phone});
    if(typeof job.path!=='string'||!storedPath.test(job.path)||!job.path.endsWith('.'+ext)||!await permitted())return;
    const bytes=await readMedia({token:env('WA_ACCESS_TOKEN'),id:media.id,kind,expectedMime:mime,phoneId:sender.phoneId,fetcher});
    if(!await permitted())return;
    const upload=await fetcher(bucket()+'/'+job.path,{
     method:'POST',headers:{...dbHeaders(),'Content-Type':mime,'x-upsert':'false'},body:bytes,
     signal:AbortSignal.timeout(10000),redirect:'error'
    });
    if(!upload.ok)throw new Error('Produce photo upload failed');
    await reply(id,phone,'publish_photo');
   }catch{
    report('wa_publish_photo_failed');
    try{await reply(id,phone,'publish_photo_help');}catch{report('wa_publish_photo_reply_failed');}
   }
  })());
 }
 async function cleanup(){
  const paths=await rpc('v2_wa_expired_publish_photos',{});
  if(!Array.isArray(paths)||paths.length>20||paths.some(path=>typeof path!=='string'||!storedPath.test(path))){
   throw new Error('Invalid expired produce photo paths');
  }
  if(!paths.length)return;
  const removed=await fetcher(bucket(),{
   method:'DELETE',headers:dbHeaders(),body:JSON.stringify({prefixes:paths}),
   signal:AbortSignal.timeout(10000),redirect:'error'
  });
  if(!removed.ok)throw new Error('Expired produce photo cleanup failed');
  for(const path of paths)await rpc('v2_wa_forget_publish_photo',{p_path:path});
 }
 return {start,cleanup};
}
