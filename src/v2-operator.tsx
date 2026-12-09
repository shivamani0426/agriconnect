import React,{useEffect,useState} from 'react';
import {client,result} from './api';
import {orderIssueLabels} from './v2-order-issues';
type OpenDispute={order_id:string;category:keyof typeof orderIssueLabels;details:string;order_status:string;seller_name:string};
type Overview={farmers:number;published:number;held:number;orders:number;delivered:number;simulated_farmer_paise:number;simulated_platform_paise:number;open_reports:number;reports:{id:string;crop:string;display_name:string;reason:string}[];held_listings:{id:string;crop:string;display_name:string}[]};
export function OperatorPanel(){
 const [allowed,setAllowed]=useState(false),[open,setOpen]=useState(false),[data,setData]=useState<Overview|null>(null),[error,setError]=useState(''),[busy,setBusy]=useState(false);
 const [disputes,setDisputes]=useState<OpenDispute[]>([]);
 useEffect(()=>{let active=true;result(client().rpc('v2_is_operator')).then(v=>{if(active)setAllowed(v===true)}).catch(()=>{});return()=>{active=false}},[]);
 async function run(fn:()=>Promise<unknown>){
  if(busy)return;
  setBusy(true);setError('');
  try{
   await fn();
   const [overview,issues]=await Promise.all([
    result(client().rpc('v2_operator_overview')),result(client().rpc('v2_operator_order_disputes'))
   ]);
   setData(overview as Overview);
   setDisputes(issues as OpenDispute[]);
  }catch(e){setError(e instanceof Error?e.message:'Operator action failed.')}
  finally{setBusy(false);}
 }
 if(!allowed)return null;
 const decide=(e:React.FormEvent<HTMLFormElement>,id:string)=>{e.preventDefault();const fd=new FormData(e.currentTarget),hold=fd.get('decision')==='hold';if(confirm(hold?'Hide this listing from future purchases? Existing orders remain unchanged.':'Dismiss this report?'))void run(()=>result(client().rpc('v2_operator_decide',{p_report:id,p_hold:hold,p_reason:String(fd.get('reason'))})))};
 function closeDispute(e:React.FormEvent<HTMLFormElement>,order:string){
  e.preventDefault();
  const fields=new FormData(e.currentTarget);
  void run(()=>result(client().rpc('v2_operator_close_dispute',{
   p_order:order,p_outcome:fields.get('outcome'),p_reason:fields.get('reason')
  })));
 }
 return <section className="panel"><button className="quiet" onClick={()=>{setOpen(!open);if(!open)void run(async()=>{})}}>{open?'Close platform administration':'Platform administration'}</button>{open&&<><h2>Platform administration</h2><p>Restricted operator workspace · simulated finance only. This does not give access to farmer stock or settlement controls.</p>{error&&<p role="alert">{error}</p>}<button disabled={busy} onClick={()=>void run(async()=>{})}>Refresh overview</button>{data&&<><div className="stats"><div><small>Farmers</small><b>{data.farmers}</b></div><div><small>Live listings</small><b>{data.published}</b></div><div><small>Delivered orders</small><b>{data.delivered}</b></div><div><small>Open reports</small><b>{data.open_reports}</b></div></div><p>Orders: {data.orders} · Held listings: {data.held}</p><p>Simulated delivered farmer value ₹{(data.simulated_farmer_paise/100).toFixed(2)} · Platform ₹{(data.simulated_platform_paise/100).toFixed(2)}</p><h3>Listing reports</h3>{data.reports.map(r=><form key={r.id} onSubmit={e=>decide(e,r.id)}><strong>{r.crop} · {r.display_name}</strong><p>Report: {r.reason}</p><label>Decision<select name="decision"><option value="dismiss">Dismiss report</option><option value="hold">Hold listing</option></select></label><label>Reason<input name="reason" minLength={5} maxLength={300} required/></label><button disabled={busy}>Confirm decision</button></form>)}<h3>Order issues</h3>
 {disputes.length===0&&<p>No open order issues.</p>}
 {disputes.map(issue=><form className="commerce" key={issue.order_id} onSubmit={e=>closeDispute(e,issue.order_id)}>
  <strong>Order #{issue.order_id.slice(0,8)} · {issue.seller_name}</strong>
  <p>{orderIssueLabels[issue.category]} · Order status: {issue.order_status}</p>
  <p style={{overflowWrap:'anywhere'}}>{issue.details}</p>
  <label>Outcome<select name="outcome"><option value="resolved">Resolve issue</option><option value="dismissed">Dismiss issue</option></select></label>
  <label>Reason shown to the customer<textarea name="reason" minLength={5} maxLength={300} required/></label>
  <button disabled={busy}>Close order issue</button>
 </form>)}
 <h3>Held listings</h3>{data.held_listings.map(r=><form key={r.id} onSubmit={e=>{e.preventDefault();const fd=new FormData(e.currentTarget);if(confirm('Release hold? Farmer must republish manually.'))void run(()=>result(client().rpc('v2_operator_release',{p_lot:r.id,p_reason:String(fd.get('reason'))})))}}><strong>{r.crop} · {r.display_name}</strong><label>Release reason<input name="reason" minLength={5} maxLength={300} required/></label><button disabled={busy}>Release hold</button></form>)}</>}</>}</section>
}
