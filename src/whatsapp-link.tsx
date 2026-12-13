import React,{useState,useEffect,useRef} from 'react';
import {client,result} from './api';
// Public display number only; never put access tokens in VITE_* variables.
const configuredNumber=import.meta.env.VITE_WHATSAPP_TEST_NUMBER;
const botNumber=configuredNumber===undefined?'+1 (555) 191-4596':/^\+[1-9][0-9]{6,14}$/.test(configuredNumber)?configuredNumber:null;
type Status={status:'linked'|'pending'|'unlinked';last4?:string;expires_at?:string};
type Ticket={code:string;expires_at:string};
export function WhatsAppLink({direct=false}:{direct?:boolean}={}){
 const automatic=direct&&import.meta.env.VITE_WA_DIRECT_INVITE_ENABLED==='true';
 const [inviteState,setInviteState]=useState<string|null>(null);
 const [status,setStatus]=useState<Status|null>(null),[ticket,setTicket]=useState<Ticket|null>(null),[phone,setPhone]=useState(''),[busy,setBusy]=useState(false),[error,setError]=useState('');
 const mounted=useRef(true);
 const requestVersion=useRef(0);
 const actionLock=useRef(false);

 async function refresh(){
  const version=++requestVersion.current;
  const isCurrent=()=>mounted.current&&requestVersion.current===version;
  const latest=await result(client().rpc('wa_status')) as Status;
  if(!isCurrent())return;
  setStatus(latest);
  setTicket(current=>current&&latest.status==='pending'&&latest.expires_at&&
   Date.parse(current.expires_at)===Date.parse(latest.expires_at)?current:null);
  const invitation=automatic&&latest.status==='pending'
   ?await result(client().rpc('v2_wa_invite_status')) as string|null
   :null;
  if(isCurrent())setInviteState(invitation);
 }

 useEffect(()=>{
  mounted.current=true;
  refresh().catch(()=>{if(mounted.current&&!actionLock.current)setError('Unable to load WhatsApp status. Refresh to try again.');});
  return ()=>{mounted.current=false;requestVersion.current++};
 },[]);
 useEffect(()=>{
  if(status?.status!=='pending'||busy)return;
  let checking=false;
  async function check(){
   if(checking||actionLock.current||document.visibilityState!=='visible')return;
   checking=true;
   try{await refresh()}
   catch{/* Keep the last known status and retry on the next check. */}
   finally{checking=false}
  }
  const timer=window.setInterval(check,5000);
  window.addEventListener('focus',check);
  window.addEventListener('online',check);
  document.addEventListener('visibilitychange',check);
  return ()=>{
   window.clearInterval(timer);
   window.removeEventListener('focus',check);
   window.removeEventListener('online',check);
   document.removeEventListener('visibilitychange',check);
  };
 },[status?.status,busy]);

 async function run(fn:()=>Promise<void>){
  if(actionLock.current)return;
  actionLock.current=true;
  requestVersion.current++;
  setBusy(true);
  setError('');
  try{await fn()}
  catch(e){if(mounted.current)setError(e instanceof Error?e.message:'Unable to complete request.')}
  finally{actionLock.current=false;if(mounted.current)setBusy(false)}
 }
 return <section className="panel"><h2>WhatsApp account</h2><p>{direct?'Link an authorized WhatsApp test number. Browse produce photos, choose items and quantities, manage your shared cart and confirm demo orders using buttons. Farmers can set their public farm name, publish produce with an optional photo, and manage listings, orders, and earnings in WhatsApp.':'Test numbers only. Your permanent account role stays the same. Send HI to choose your language and use simple numbered menus. Confirm orders and harvests with buttons. Customers can browse produce and preview simulated orders. Farmers can submit harvests for FPO approval and send a crop photo. If several harvests are pending, use PHOTO followed by the exact crop name. Linked FPO managers can use the guided menu to review harvests, manage orders and memberships, and view inventory. Customers can cancel eligible confirmed test orders using option 4. Linked FPO managers can also send ALERTS to view unread activity and current workload. Farmer and manager ordering is disabled.'}</p>
 {error&&<p role="alert">{error}</p>}
 <p role="status">{status?.status==='linked'?'Linked · number ending '+status.last4:status?.status==='pending'?'Awaiting WhatsApp confirmation · number ending '+status.last4:status?.status==='unlinked'?'Not linked':'Checking status…'}</p>
 <button className="quiet" disabled={busy} onClick={()=>void run(refresh)}>Refresh linking status</button>
 {status&&status.status!=='linked'&&<form onSubmit={e=>{e.preventDefault();const sendInvite=automatic&&(e.nativeEvent as SubmitEvent).submitter?.getAttribute('data-invite')==='yes';void run(async()=>{const digits=phone.trim().replace(/^\+/,'');if(!/^[1-9][0-9]{6,14}$/.test(digits))throw Error('Enter country code and phone number, digits only.');if(sendInvite){await result(client().rpc('v2_wa_invite',{p_phone:digits,p_consent:true}));if(mounted.current)setTicket(null);}else{const t=await result(client().rpc('wa_begin',{p_phone:digits})) as Ticket;if(mounted.current){setTicket(t);setStatus({status:'pending',last4:digits.slice(-4),expires_at:t.expires_at});}}await refresh();});}}><label>WhatsApp phone number (with country code)<input type="tel" value={phone} onChange={e=>setPhone(e.target.value)} placeholder="91XXXXXXXXXX" autoComplete="tel" required maxLength={16}/></label><label className="checkline"><input type="checkbox" required/>I consent to linking this test number to my account{automatic?' and receiving the requested verification message':''}.</label>{automatic&&<button data-invite="yes" disabled={busy}>Send WhatsApp verification</button>}<button disabled={busy}>Generate linking code</button></form>}
 {inviteState&&status?.status==='pending'&&<p role="status">{inviteState==='accepted'?'Verification submitted to WhatsApp. Tap the verification button on your phone; delivery is not yet confirmed.':inviteState==='queued'||inviteState==='sending'?'Verification requested. Refresh status after the message arrives.':'Automatic delivery not confirmed. You may use manual linking.'}</p>}
 {ticket&&status?.status==='pending'&&<div><p>Send this exact message to AgriConnect test number {botNumber??'(ask your project administrator for the current test number)'} within 10 minutes. Do not share this code with anyone else.</p><code style={{overflowWrap:'anywhere'}}>LINK {ticket.code}</code><p>Expires {new Date(ticket.expires_at).toLocaleTimeString()}</p><button className="quiet" disabled={busy} onClick={()=>void run(async()=>{await navigator.clipboard.writeText('LINK '+ticket.code);})}>Copy linking message</button></div>}
 {status&&status.status!=='unlinked'&&<button className="quiet" disabled={busy} onClick={()=>{if(window.confirm('Remove WhatsApp connection and any pending code?'))void run(async()=>{await result(client().rpc('wa_unlink'));if(mounted.current)setTicket(null);await refresh();});}}>{status.status==='linked'?'Unlink WhatsApp':'Cancel linking'}</button>}
 </section>;
}
