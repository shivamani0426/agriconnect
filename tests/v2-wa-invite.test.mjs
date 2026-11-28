import test from 'node:test';
import assert from 'node:assert/strict';
import {inviteConfig,invitationPayload,drainInvites} from '../supabase/functions/whatsapp-webhook/invite.mjs';
import {createHandler,signature,PHONE_ID,WABA_ID} from '../supabase/functions/whatsapp-webhook/handler.mjs';
const phone='919000008003',other='919000008009',code='12345678-1234-4123-8123-123456789abc';
const settings={WA_DIRECT_MARKET_ENABLED:'true',WA_DIRECT_INVITE_ENABLED:'true',WA_RELAY_V2_ENABLED:'true',WA_TEST_REPLIES_ENABLED:'true',WA_DIRECT_INVITE_TEMPLATE:'agriconnect_link',WA_ACCESS_TOKEN:'mock-only',WA_TEST_RECIPIENTS:phone,WA_APP_SECRET:'test-secret'};
test('08H: approved template payload format and fail-closed flags',()=>{
 const c=inviteConfig(k=>settings[k]);assert.ok(c);
 assert.equal(invitationPayload(phone,code,c).template.components[0].parameters[0].payload,'LINK '+code);
 for(const key of ['WA_DIRECT_MARKET_ENABLED','WA_DIRECT_INVITE_ENABLED','WA_RELAY_V2_ENABLED','WA_TEST_REPLIES_ENABLED','WA_ACCESS_TOKEN','WA_DIRECT_INVITE_TEMPLATE'])assert.equal(inviteConfig(k=>k===key?undefined:settings[k]),null);
 assert.throws(()=>invitationPayload(phone,'bad',c));
});
test('08H: only authorized recipient claimed and ambiguous outcome never resent by worker',async()=>{
 const calls=[];let sends=0,claimed=false;const rpc=async(name,p)=>{calls.push([name,p]);if(name==='v2_wa_invite_take'){assert.equal(p.p_phone,phone);if(claimed)return null;claimed=true;return {id:code,code}}};
 const opts={env:k=>settings[k],rpc,fetcher:async()=>{sends++;throw Error('ambiguous')}};
 await drainInvites(opts);await drainInvites(opts);
 assert.equal(sends,1);assert.ok(calls.some(([n,p])=>n==='v2_wa_invite_finish'&&p.p_state==='unknown'));
});
test('08H: signed template reply must be from allowlisted phone and is routed to existing redemption',async()=>{
 const calls=[];const now=1700000000000;
 const handle=createHandler({env:k=>settings[k],prepare:async v=>calls.push(v),dispatch:async()=>{},now:()=>now});
 async function post(from,secret=settings.WA_APP_SECRET,payload='LINK '+code){
 const body=JSON.stringify({object:'whatsapp_business_account',entry:[{id:WABA_ID,changes:[{field:'messages',value:{metadata:{phone_number_id:PHONE_ID},messages:[{id:'wamid.test-invite',from,type:'button',timestamp:String(now/1000),button:{payload}}]}}]}]});
 return handle(new Request('https://example.invalid',{method:'POST',headers:{'x-hub-signature-256':await signature(secret,new TextEncoder().encode(body))},body}));
 }
 assert.equal((await post(phone,'bad-secret')).status,403);
 await post(other);await post(phone,settings.WA_APP_SECRET,'LINK bad');
 assert.equal(calls.length,0);
 assert.equal((await post(phone)).status,200);
 assert.equal(calls.length,1);assert.equal(calls[0].route,'link');assert.equal(calls[0].command,code);assert.equal(calls[0].phone,phone);
});
