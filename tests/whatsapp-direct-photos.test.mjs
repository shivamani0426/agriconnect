import test from 'node:test';
import assert from 'node:assert/strict';
import {createDirectPhotos} from '../supabase/functions/whatsapp-webhook/direct-photos.mjs';

const phone='919000002111',id='a'.repeat(64);
const path='00000000-0000-4000-8000-000000000111/00000000-0000-4000-8000-000000000112.jpg';
const caption='Tomato | 2 | 30 | B | 2026-01-02';
const image={id,phone,kind:'image',media:{id:'123456',mime_type:'image/jpeg',caption}};
const bucket='https://project.example.invalid/storage/v1/object/v2-produce-photos';
const settings={WA_DIRECT_MARKET_ENABLED:'true',WA_RELAY_V2_ENABLED:'true',WA_TEST_REPLIES_ENABLED:'true',
 WA_TEST_RECIPIENTS:phone,WA_ACCESS_TOKEN:'test-only',SUPABASE_URL:'https://project.example.invalid'};
const bytes=new Uint8Array([255,216,255,217]);
const options={env:name=>settings[name],dbHeaders:()=>({apikey:'test-only'}),defer:task=>task};

test('only a claimed and still permitted photo is staged, then previewed',async()=>{
 const calls=[];
 const adapter=createDirectPhotos({...options,rpc:async(name,args)=>{
  calls.push([name,args]);return name==='v2_wa_claim_publish_photo'?{state:'claimed',path}:true;
 },readMedia:async args=>{
  assert.equal(args.kind,'image');assert.equal(args.id,image.media.id);return bytes;
 },fetcher:async(url,request)=>{
  assert.equal(url,bucket+'/'+path);assert.equal(request.method,'POST');assert.equal(request.redirect,'error');
  assert.equal(request.headers['x-upsert'],'false');assert.deepEqual(request.body,bytes);
  return new Response(null,{status:200});
 },dispatch:async(...args)=>calls.push(['dispatch',args])});
 await adapter.start(image);
 assert.deepEqual(calls.map(([name])=>name),[
  'v2_wa_claim_publish_photo','v2_wa_publish_photo_permitted','v2_wa_publish_photo_permitted','v2_wa_prepare','dispatch'
 ]);
 assert.deepEqual(calls[0][1],{p_id:id,p_phone:phone,p_ext:'jpg',p_caption:caption});
 assert.equal(calls[3][1].p_route,'publish_photo');
});

test('unlinked or revoked drafts cannot upload and disabled or unallowlisted events are ignored',async()=>{
 let claimState='unavailable',checks=0,downloads=0;
 const adapter=createDirectPhotos({...options,rpc:async name=>{
  if(name==='v2_wa_claim_publish_photo')return {state:claimState,path};
  if(name==='v2_wa_publish_photo_permitted')return ++checks===1;
  assert.fail(name);
 },readMedia:async()=>{downloads++;return bytes},fetcher:async()=>assert.fail('forbidden upload'),
 dispatch:async()=>assert.fail('no delivery')});
 await adapter.start({...image,phone:'919000000000'});
 await adapter.start(image);
 assert.equal(checks,0);
 assert.equal(downloads,0);
 claimState='claimed';
 await adapter.start(image);
 assert.equal(checks,2);
 assert.equal(downloads,1);
});

test('expired photos are deleted by exact Storage paths before their ledger is cleared',async()=>{
 const rpcCalls=[];
 const adapter=createDirectPhotos({...options,rpc:async(name,args)=>{
  rpcCalls.push([name,args]);return name==='v2_wa_expired_publish_photos'?[path]:null;
 },fetcher:async(url,request)=>{
  assert.equal(url,bucket);assert.equal(request.method,'DELETE');
  assert.deepEqual(JSON.parse(request.body),{prefixes:[path]});
  return Response.json([]);
 }});
 await adapter.cleanup();
 assert.deepEqual(rpcCalls,[['v2_wa_expired_publish_photos',{}],['v2_wa_forget_publish_photo',{p_path:path}]]);
});
