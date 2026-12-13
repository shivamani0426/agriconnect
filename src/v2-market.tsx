import React,{useEffect,useRef,useState} from 'react';
import {client,result} from './api';
import {ProducePhoto} from './produce-photo';
import {orderIssueLabels,type OrderIssue} from './v2-order-issues';
import './order-tracking.css';
const money=(p:number)=>new Intl.NumberFormat('en-IN',{style:'currency',currency:'INR'}).format(p/100);
type Product={lot_id:string;seller_id:string;seller_name:string;crop:string;declared_grade:string;price_paise_per_kg:number;available_kg:number;has_photo:boolean};
type CatalogueFilters={query:string;grade:string};
const emptyCatalogueFilters:CatalogueFilters={query:'',grade:''};
type Line={lot_id:string;crop:string;seller_name:string;quantity_kg:number;quoted_price:number;current_price:number;available_kg:number;published:boolean};
type Cart={revision:number;lines:Line[]};
type CheckoutAttempt={key:string;revision:number;address?:string};
type OrderLine={id:string;crop:string;quantity_kg:number;gross_paise:number;stars:number|null};
type OrderEvent={status:string;created_at:string};
type Order={id:string;created_at:string;status:string;seller_name:string;address:string|null;gross_paise:number;farmer_paise:number;platform_paise:number;payment_status:string;lines:OrderLine[];dispute?:OrderIssue|null;events?:OrderEvent[]};
type OrderCursor=Pick<Order,'id'|'created_at'>;
type OrderStage={status:string;label:string;farmerAction?:string;farmerPrompt:string;customerPrompt:string};
const orderStages:OrderStage[]=[
 {status:'pending',label:'Placed',farmerAction:'Accept order',farmerPrompt:'Accept the order to start preparing it.',customerPrompt:'Waiting for the farmer to accept the order.'},
 {status:'accepted',label:'Accepted',farmerAction:'Mark packed',farmerPrompt:'Pack the produce and mark the order as packed.',customerPrompt:'The farmer is preparing your order.'},
 {status:'packed',label:'Packed',farmerAction:'Dispatch',farmerPrompt:'Mark the order as dispatched when it leaves the farm.',customerPrompt:'The farmer will dispatch your order next.'},
 {status:'dispatched',label:'Dispatched',farmerAction:'Mark arrived',farmerPrompt:'Mark the order as arrived once it reaches the customer.',customerPrompt:'Your order is on its way.'},
 {status:'arrived',label:'Arrived',farmerPrompt:'Waiting for the customer to confirm receipt.',customerPrompt:'Confirm receipt once you have the produce.'},
 {status:'delivered',label:'Receipt confirmed',farmerPrompt:'The customer confirmed receipt.',customerPrompt:'You confirmed receipt.'}
];
const paymentStatusLabels:Record<string,string>={simulated_paid:'Demo payment recorded',simulated_refunded:'Demo refund recorded'};
const orderTime=new Intl.DateTimeFormat('en-IN',{dateStyle:'medium',timeStyle:'short',timeZone:'Asia/Kolkata'});

function orderNextStep(stage:OrderStage,farmer:boolean,issue?:OrderIssue|null){
 if(issue?.status==='open')return farmer?'Respond to the reported issue below.':'Waiting for the farmer to respond to your issue.';
 if(issue?.status==='responded')return farmer?'Waiting for the customer to review your response.':'Review the farmer’s response and choose how to continue.';
 return farmer?stage.farmerPrompt:stage.customerPrompt;
}

function OrderActivity({order,current}:{order:Order;current:number}){
 const timestamps=new Map((order.events??[]).map(event=>[event.status,event.created_at]));
 if(!timestamps.has('pending'))timestamps.set('pending',order.created_at);
 const cancelled=order.status==='cancelled';
 const steps=cancelled?[
  ...orderStages.filter(stage=>timestamps.has(stage.status)),
  {status:'cancelled',label:'Cancelled'}
 ]:orderStages;
 const active=cancelled?steps.length-1:current;
 return <ol className="order-activity" aria-label="Order timeline">
  {steps.map((step,i)=>{
   const time=timestamps.get(step.status);
   return <li key={step.status} data-stage={i<active?'complete':i===active?'current':'upcoming'} aria-current={i===active?'step':undefined}>
    <span className="order-activity-marker" aria-hidden="true">{i<active?'✓':''}</span>
    <div><span className="order-activity-label">{step.label}</span>
     {time&&<time dateTime={time}>{orderTime.format(new Date(time))} IST</time>}
    </div>
   </li>;
  })}
 </ol>;
}
function DeliveryTimeline({order,current,initiallyOpen}:{order:Order;current:number;initiallyOpen:boolean}){
 const [open,setOpen]=useState(initiallyOpen);
 return <details className="order-tracking-timeline" open={open} onToggle={event=>setOpen(event.currentTarget.open)}>
  <summary>Delivery timeline</summary>
  <OrderActivity order={order} current={current}/>
 </details>;
}
// The database stores whole grams and rounds each line to the nearest paise.
const grams=(kg:number)=>Math.round(kg*1000);
const minimumWeight=(pricePaise:number)=>Math.ceil(500/pricePaise)/1000;
function linePaise(line:Line){
 return Number((BigInt(grams(line.quantity_kg))*BigInt(line.quoted_price)+500n)/1000n);
}
function nextQuantity(product:Product,lines:Line[]){
 const current=grams(lines.find(line=>line.lot_id===product.lot_id)?.quantity_kg??0);
 const stock=grams(product.available_kg);
 return current>=stock?null:Math.min(stock,current+1000)/1000;
}
const cataloguePageSize=50;
const orderPageSize=25;
const orderRefreshInterval=30_000;
const cartRefreshInterval=30_000;
type Rankings={top_selling:{seller_id:string;display_name:string;delivered_orders:number}[];top_rated:{seller_id:string;display_name:string;rating:number;buyers:number}[]};
const rpc=async<T,>(name:string,args:Record<string,unknown>={})=>await result(client().rpc(name,args)) as T;
function restoreCheckout(storageKey:string):CheckoutAttempt|null{
 try{
  const saved=JSON.parse(sessionStorage.getItem(storageKey)??'null');
  if(typeof saved?.key==='string'&&/^[a-f0-9-]{36}$/i.test(saved.key)&&Number.isSafeInteger(saved.revision)&&saved.revision>=0){
   return {key:saved.key,revision:saved.revision};
  }
 }catch{/* Recoverable only while mounted if browser storage is unavailable. */}
 return null;
}
function useActions(uid:string){
 const lock=useRef(false),live=useRef(false);
 const [busy,setBusy]=useState(false),[error,setError]=useState(''),[notice,setNotice]=useState('');
 useEffect(()=>{live.current=true;return()=>{live.current=false}},[]);
 async function act(fn:()=>Promise<void>){if(lock.current)return;lock.current=true;setBusy(true);setError('');setNotice('');
 try{const {data,error}=await client().auth.getSession();if(!live.current||error||data.session?.user.id!==uid)throw new Error('Session changed. Sign in again.');await fn()}catch(e){if(live.current)setError(e instanceof Error?e.message:'Request failed. Try again.')}finally{lock.current=false;if(live.current)setBusy(false)}}
 return {busy,error,notice,setNotice,act,actionLock:lock};
}
export function CustomerMarket({uid}:{uid:string}){
 const storageKey='agriconnect:checkout:'+uid;
 const [savedCheckout]=useState(()=>restoreCheckout(storageKey));
 const attempt=useRef<CheckoutAttempt|null>(savedCheckout);
 const [tab,setTab]=useState(savedCheckout?'cart':'market'),[products,setProducts]=useState<Product[]>([]),[cart,setCart]=useState<Cart>({revision:0,lines:[]}),[query,setQuery]=useState(''),[more,setMore]=useState(false),[address,setAddress]=useState('');
 const [rank,setRank]=useState<Rankings|null>(null);
 const [catalogueLoaded,setCatalogueLoaded]=useState(false),[cartLoaded,setCartLoaded]=useState(false);
 const [grade,setGrade]=useState('');
 const [appliedFilters,setAppliedFilters]=useState(emptyCatalogueFilters);
 const [failedCatalogue,setFailedCatalogue]=useState<{filters:CatalogueFilters;after?:string}|null>(null);
 const [cartSync,setCartSync]=useState<'updated'|'delayed'|null>(null);
 const [quantityEdits,setQuantityEdits]=useState<Map<string,number>>(new Map());
 const unsaved=cart.lines.some(line=>quantityEdits.get(line.lot_id)===line.quantity_kg);
 function trackQuantity(line:Line,value:number){
  setQuantityEdits(previous=>{
   const edits=new Map(previous);
   if(value===Number(line.quantity_kg))edits.delete(line.lot_id);
   else edits.set(line.lot_id,line.quantity_kg);
   return edits;
  });
 }
 // Each input remounts when its own saved quantity changes. Keep edits on other lines.
 useEffect(()=>{
  setQuantityEdits(previous=>{
   if(!previous.size)return previous;
   const remaining=new Map<string,number>();
   if(tab==='cart')for(const line of cart.lines){
    if(previous.get(line.lot_id)===line.quantity_kg)remaining.set(line.lot_id,line.quantity_kg);
   }
   return remaining.size===previous.size?previous:remaining;
  });
 },[cart.lines,tab]);
 const cartPanel=useRef<HTMLElement>(null);
 const {busy,error,notice,setNotice,act,actionLock}=useActions(uid);
 async function getListings(filters:CatalogueFilters,after?:string){
  let rows:Product[];
  try{
   rows=await rpc<Product[]>('v2_search_catalogue',{
    p_query:filters.query,p_after:after??null,p_limit:cataloguePageSize+1,p_grade:filters.grade||null
   });
  }catch{
   setFailedCatalogue({filters,after});
   if(after)throw new Error('Could not load more listings. Showing the results already loaded.');
   throw new Error(catalogueLoaded?'The search could not load. Showing the previous results.':'Could not load the marketplace. Try again.');
  }
  setFailedCatalogue(null);
  const page=rows.slice(0,cataloguePageSize);
  setProducts(current=>after?[...current,...page]:page);
  setMore(rows.length>cataloguePageSize);
  setAppliedFilters(filters);
  setCatalogueLoaded(true);
 }
 async function readCart(signal?:AbortSignal){
  const request=client().rpc('v2_cart');
  return await result(signal?request.abortSignal(signal):request) as Cart;
 }
 async function refreshCart(){
  setCart(await readCart());
  setCartLoaded(true);
  setCartSync(null);
 }
 async function refreshMarket(){
  const loads=await Promise.allSettled([getListings(appliedFilters),refreshCart()]);
  if(loads[0].status==='rejected')throw new Error('Could not load the marketplace. Try again.');
  if(loads[1].status==='rejected')throw new Error('Could not load your cart. Try again.');
 }
 async function refreshRankings(){
  try{setRank(await rpc<Rankings>('v2_rankings'))}catch{throw new Error('Could not load farmer rankings. Try again.')}
 }
 useEffect(()=>{void act(savedCheckout?refreshCart:refreshMarket)},[]);
 useEffect(()=>{
  if(!cartLoaded||busy||attempt.current||(tab!=='cart'&&tab!=='market'))return;
  const controller=new AbortController();
  const {signal}=controller;
  let pending=false;
  function canRefresh(){
   const active=document.activeElement;
   const editing=active instanceof HTMLInputElement&&active.name==='qty'&&cartPanel.current?.contains(active);
   return !signal.aborted&&!actionLock.current&&!attempt.current&&document.visibilityState==='visible'&&!editing;
  }
  async function syncCart(){
   if(pending||!canRefresh())return;
   pending=true;
   try{
    const {data,error}=await client().auth.getSession();
    if(error||data.session?.user.id!==uid||!canRefresh())return;
    const next=await readCart(signal);
    if(!canRefresh()||next.revision<cart.revision)return;
    setCart(next);
    setCartSync(current=>next.revision>cart.revision?'updated':current==='updated'?current:null);
   }catch{
    if(canRefresh())setCartSync('delayed');
   }finally{pending=false;}
  }
  function syncAfterQuantityEdit(event:FocusEvent){
   const target=event.target;
   if(target instanceof HTMLInputElement&&target.name==='qty'&&cartPanel.current?.contains(target)){
    queueMicrotask(syncCart);
   }
  }
  const timer=tab==='cart'?window.setInterval(syncCart,cartRefreshInterval):undefined;
  window.addEventListener('focus',syncCart);
  window.addEventListener('online',syncCart);
  document.addEventListener('visibilitychange',syncCart);
  document.addEventListener('focusout',syncAfterQuantityEdit);
  return ()=>{
   controller.abort();
   window.clearInterval(timer);
   window.removeEventListener('focus',syncCart);
   window.removeEventListener('online',syncCart);
   document.removeEventListener('visibilitychange',syncCart);
   document.removeEventListener('focusout',syncAfterQuantityEdit);
  };
 },[uid,tab,busy,cartLoaded,cart.revision]);
 const total=cart.lines.reduce((n,l)=>n+linePaise(l),0);
 const stale=cart.lines.some(l=>!l.published||Number(l.available_kg)<Number(l.quantity_kg)||l.current_price!==l.quoted_price);
 function setLine(id:string,qty:number,price:number){
  void act(async()=>{
   if(attempt.current)throw new Error('Retry the previous checkout before editing your cart.');
   if(qty>0&&qty<minimumWeight(price))throw new Error('Minimum order is '+minimumWeight(price)+' kg at this price.');
   const {error}=await client().rpc('v2_cart_set',{p_lot:id,p_qty:qty,p_price:price,p_revision:cart.revision});
   if(error){
    if(error.code==='P0001'&&error.message==='Cart changed; refresh'){
     await refreshCart();
     throw new Error('Your cart changed in another session. Review the latest quantities and try again.');
    }
    if(error.code==='P0001'&&error.message==='Stock or price changed; refresh'){
     if(tab==='market')await refreshMarket();
     else await refreshCart();
     throw new Error('Stock or price changed. Review the latest details before trying again.');
    }
    throw new Error(error.message);
   }
   await refreshCart();
   setNotice('Cart updated.');
  });
 }
 function clearCheckout(){
  attempt.current=null;
  try{sessionStorage.removeItem(storageKey)}catch{/* Browser storage may be unavailable. */}
 }
 function finishCheckout(message:string){
  clearCheckout();
  setAddress('');
  setCart(previous=>({...previous,lines:[]}));
  setCartLoaded(false);
  setCartSync(null);
  setTab('orders');
  setNotice(message);
 }
 function checkout(e:React.FormEvent<HTMLFormElement>){
  e.preventDefault();
  void act(async()=>{
   const submittedAddress=attempt.current?.address??address.trim();
   if(submittedAddress.length<5||submittedAddress.length>300)throw new Error('Enter a demo delivery address between 5 and 300 characters.');
   if(!attempt.current){
    if(unsaved)throw new Error('Update your quantities before checkout.');
    if(stale||!cart.lines.length)throw new Error('Refresh your cart first.');
    const intent={key:crypto.randomUUID(),revision:cart.revision};
    attempt.current={...intent,address:submittedAddress};
    try{sessionStorage.setItem(storageKey,JSON.stringify(intent))}catch{/* In-memory retries still work. */}
   }
   const current=attempt.current;
   current.address=submittedAddress;
   const response=await client().rpc('v2_checkout',{p_request:current.key,p_revision:current.revision,p_address:submittedAddress});
   if(response.error){
    if(response.error.code==='P0001'){
     if(response.error.message==='Checkout request conflict'){
      finishCheckout('This checkout was already recorded. Check your orders.');
      return;
     }
     clearCheckout();
     await refreshCart();
    }
    throw new Error(response.error.message);
   }
   finishCheckout('Demo order submitted to your farmers. No money charged.');
  });
 }
 return <section><h1>Fresh from our farmers</h1><p>Shop directly from independent farmers. Quality grades are farmer-declared.</p>
 <div className="category-tabs" role="group" aria-label="Customer dashboard sections">{[['market','Marketplace'],['cart',cartLoaded?'Cart ('+cart.lines.length+')':'Cart'],['orders','My orders'],['rankings','Farmer rankings']].map(([k,t])=><button key={k} aria-pressed={tab===k} className={tab===k?'active':'quiet'} disabled={busy} onClick={()=>{setTab(k);if(k==='rankings')void act(refreshRankings);if(k==='market')void act(refreshMarket);if(k==='cart')void act(refreshCart)}}>{t}</button>)}</div>
 {error&&<p role="alert" className="alert">{error}</p>}{notice&&<p role="status" className="notice">{notice}</p>}
 {tab==='market'&&<>{(!catalogueLoaded||!cartLoaded)&&error&&<button className="quiet" disabled={busy} onClick={()=>void act(refreshMarket)}>Retry marketplace</button>}{catalogueLoaded&&cartLoaded&&failedCatalogue&&!failedCatalogue.after&&<button className="quiet" disabled={busy}
  onClick={()=>void act(()=>getListings(failedCatalogue.filters,failedCatalogue.after))}>
  Retry search
 </button>}{!catalogueLoaded&&!error&&<p role="status">Loading marketplace…</p>}<form className="inline" role="search" onSubmit={e=>{e.preventDefault();void act(()=>getListings({query:query.trim(),grade}))}}><label>Search produce or farmer<input type="search" value={query} maxLength={100} onChange={e=>setQuery(e.target.value)}/></label><label>Declared grade<select value={grade} onChange={e=>setGrade(e.target.value)}><option value="">All grades</option><option value="A">Grade A</option><option value="B">Grade B</option><option value="C">Grade C</option></select></label><button disabled={busy}>Search</button>{(appliedFilters.query||appliedFilters.grade)&&<button type="button" className="quiet" disabled={busy} onClick={()=>{setQuery('');setGrade('');void act(()=>getListings(emptyCatalogueFilters))}}>Clear filters</button>}</form><div className="cards">{products.map(p=>{const next=nextQuantity(p,cart.lines);const minimum=minimumWeight(p.price_paise_per_kg);const belowMinimum=p.available_kg<minimum;return <article key={p.lot_id} className="panel product"><ProducePhoto lotId={p.lot_id} crop={p.crop} alt={p.crop+' from '+p.seller_name} hasPhoto={p.has_photo}/><h3 id={'product-name-'+p.lot_id}>{p.crop}</h3><p>Farmer: {p.seller_name}</p><p>Declared grade {p.declared_grade}</p><strong>{money(p.price_paise_per_kg)}/kg</strong><p>{p.available_kg} kg available</p>{belowMinimum&&<p>Minimum order is {minimum} kg at this price.</p>}<button aria-describedby={'product-name-'+p.lot_id} disabled={busy||!cartLoaded||Boolean(attempt.current)||next===null||belowMinimum} onClick={()=>next!==null&&setLine(p.lot_id,next,p.price_paise_per_kg)}>{belowMinimum?"Below minimum weight":next===null?"Stock limit reached":"Add to cart"}</button></article>})}</div>{catalogueLoaded&&!busy&&!error&&!products.length&&<p>{(appliedFilters.query||appliedFilters.grade)?'No produce matches your filters.':'No produce currently available.'}</p>}{more&&<button disabled={busy} onClick={()=>void act(()=>failedCatalogue?.after
  ?getListings(failedCatalogue.filters,failedCatalogue.after)
  :getListings(appliedFilters,products.at(-1)?.lot_id))}>
  {failedCatalogue?.after?'Retry loading more':'Load more'}
 </button>}</>}
 {tab==='cart'&&<section className="panel" ref={cartPanel}><h2>Your shared cart</h2><button className="quiet" disabled={busy} onClick={()=>void act(refreshCart)}>Refresh cart</button>{cartSync&&<p role="status">{cartSync==='updated'?'Cart updated from another session.':'Could not sync your cart. Use Refresh cart to try again.'}</p>}{!cartLoaded&&!error&&<p role="status">Loading your cart…</p>}{cart.lines.map(l=>{const minimum=minimumWeight(l.current_price);const canUpdate=l.published&&l.available_kg>=minimum;return <article className="item" key={l.lot_id}><div><h3 id={'cart-item-name-'+l.lot_id}>{l.crop}</h3><p>{l.seller_name} · {money(l.current_price)}/kg</p>{(!l.published||l.current_price!==l.quoted_price||l.available_kg<l.quantity_kg)&&<p role="status">Stock or price changed. Update or remove this item.</p>}{l.published&&minimum>.001&&<p>Minimum order is {minimum} kg at this price.{!canUpdate&&' Remove this item to continue.'}</p>}<form onSubmit={e=>{e.preventDefault();setLine(l.lot_id,Number(new FormData(e.currentTarget).get('qty')),l.current_price)}}><label>Quantity (kg)<input key={l.quantity_kg} name="qty" aria-describedby={'cart-item-name-'+l.lot_id} disabled={busy||Boolean(attempt.current)||!canUpdate} onChange={e=>trackQuantity(l,e.currentTarget.valueAsNumber)} type="number" min={minimum} max={l.available_kg} step=".001" defaultValue={l.quantity_kg} required/></label><button disabled={busy||Boolean(attempt.current)||!l.published}>Update quantity and price</button></form><button className="quiet" aria-describedby={'cart-item-name-'+l.lot_id} disabled={busy||Boolean(attempt.current)} onClick={()=>setLine(l.lot_id,0,l.current_price)}>Remove item</button></div></article>})}
 {unsaved&&<p role="status">Update each edited quantity before checkout. The subtotal shows saved quantities.</p>}
 {cartLoaded&&<h3>Produce subtotal: {money(total)}</h3>}{cartLoaded&&!cart.lines.length&&!attempt.current&&<p>Your cart is empty.</p>}
 {(cart.lines.length>0||attempt.current)&&<form onSubmit={checkout}><label>Demo delivery address<input value={address} onChange={e=>setAddress(e.target.value)} minLength={5} maxLength={300} disabled={Boolean(attempt.current?.address)} required/></label>{attempt.current&&!attempt.current.address&&<p>Re-enter the same demo address to check your previous submission.</p>}<p>Separate orders for each farmer. Simulated payment only; no actual fees or delivery charges.</p><label className="checkline"><input key={cart.revision} type="checkbox" required/>I confirm this demo purchase.</label><button disabled={busy||(!attempt.current&&(stale||unsaved))}>{attempt.current?'Retry same checkout':'Confirm demo order'}</button></form>}</section>}
 {tab==='orders'&&<DirectOrders uid={uid} farmer={false}/>}
 {tab==='rankings'&&(rank?<><section className="panel"><h2>Top-selling farmers</h2>{rank.top_selling.map((r,i)=><p key={r.seller_id}>{i+1}. {r.display_name} — {r.delivered_orders} delivered orders</p>)}{!rank.top_selling.length&&<p>Rankings appear after confirmed deliveries.</p>}</section><section className="panel"><h2>Top-rated farmers</h2>{rank.top_rated.map((r,i)=><p key={r.seller_id}>{i+1}. {r.display_name} — {r.rating}/5 · {r.buyers} verified buyers</p>)}{!rank.top_rated.length&&<p>At least three distinct verified buyers are required.</p>}</section></>:error?<button className="quiet" disabled={busy} onClick={()=>void act(refreshRankings)}>Retry farmer rankings</button>:<p role="status">Loading farmer rankings…</p>)}
 </section>
}
export function DirectOrders({uid,farmer}:{uid:string;farmer:boolean}){
 const [orders,setOrders]=useState<Order[]>([]),[earn,setEarn]=useState<{delivered_paise:number;pending_paise:number;cancelled_paise:number}|null>(null);
 const [ordersLoaded,setOrdersLoaded]=useState(false);
 const [updatesDelayed,setUpdatesDelayed]=useState(false);
 const [cursors,setCursors]=useState<(OrderCursor|null)[]>([null]),[more,setMore]=useState(false);
 const {busy,error,notice,setNotice,act,actionLock}=useActions(uid);
 const showingNewest=cursors.length===1;
 async function fetchOrderPage(cursor?:OrderCursor|null,signal?:AbortSignal){
  const request=client().rpc('v2_order_history',{
   p_before:cursor?.created_at??null,p_after_id:cursor?.id??null,p_limit:orderPageSize+1
  });
  return await result(signal?request.abortSignal(signal):request) as Order[];
 }
 function applyOrderPage(rows:Order[]){
  setOrders(rows.slice(0,orderPageSize));
  setMore(rows.length>orderPageSize);
  setOrdersLoaded(true);
  setUpdatesDelayed(false);
 }
 async function showPage(next:(OrderCursor|null)[]){
  const rows=await fetchOrderPage(next.at(-1)).catch(()=>{throw new Error('Could not load your orders. Try again.')});
  applyOrderPage(rows);
  setCursors(next);
 }
 async function refresh(){
  await showPage(cursors);
  if(farmer)setEarn(await rpc('v2_earnings'));
 }
 useEffect(()=>{void act(refresh)},[]);
 useEffect(()=>{
  if(!ordersLoaded||!showingNewest||busy)return;
  const controller=new AbortController();
  const {signal}=controller;
  let pending=false;
  const canRefresh=()=>!signal.aborted&&!actionLock.current&&document.visibilityState==='visible';
  async function checkForUpdates(){
   if(pending||!canRefresh())return;
   pending=true;
   try{
    const {data,error}=await client().auth.getSession();
    if(error||data.session?.user.id!==uid||!canRefresh())return;
    const rows=await fetchOrderPage(null,signal);
    if(!canRefresh())return;
    applyOrderPage(rows);
    if(farmer){
     const earnings=await result(client().rpc('v2_earnings').abortSignal(signal));
     if(canRefresh())setEarn(earnings);
    }
   }catch{if(canRefresh())setUpdatesDelayed(true)}
   finally{pending=false}
  }
  const timer=window.setInterval(checkForUpdates,orderRefreshInterval);
  document.addEventListener('visibilitychange',checkForUpdates);
  window.addEventListener('online',checkForUpdates);
  return ()=>{
   controller.abort();
   window.clearInterval(timer);
   document.removeEventListener('visibilitychange',checkForUpdates);
   window.removeEventListener('online',checkForUpdates);
  };
 },[uid,farmer,busy,ordersLoaded,showingNewest]);
 function transition(id:string,next:string){
  void act(async()=>{
   const {error}=await client().rpc('v2_transition',{p_order:id,p_next:next});
   if(error){
    if(error.code==='P0001'&&[
     'Transition not permitted',
     'Receipt is on hold while this order dispute is open',
     'Order unavailable'
    ].includes(error.message)){
     try{await showPage(cursors)}
     catch{throw new Error('This order changed before your update. Use Refresh orders to see its latest status.')}
     throw new Error('This order changed before your update. Review its latest status below.');
    }
    throw new Error(error.message);
   }
   setNotice('Order updated.');
   await refresh();
  });
 }
 function respondToIssue(event:React.FormEvent<HTMLFormElement>,orderId:string){
  event.preventDefault();
  const response=new FormData(event.currentTarget).get('response');
  void act(async()=>{
   await rpc('v2_respond_order_dispute',{p_order:orderId,p_response:response});
   await refresh();
   setNotice('Response sent to the customer.');
  });
 }
 function decideResponse(order:Order,accept:boolean){
  void act(async()=>{
   const {error}=await client().rpc('v2_decide_order_response',{
    p_order:order.id,p_accept:accept,p_response:order.dispute?.resolution
   });
   if(error){
    if(error.code==='P0001'&&error.message==='The farmer’s response has changed. Refresh this order.'){
     try{await showPage(cursors)}
     catch{throw new Error('The response changed. Use Refresh orders to review it again.')}
     throw new Error('The response changed. Review the latest order issue below.');
    }
    throw new Error(error.message);
   }
   await refresh();
   setNotice(accept?'Order issue resolved.':'Issue returned to the farmer.');
  });
 }
 return <section className="panel"><h2>{farmer?'Customer orders and earnings':'My direct orders'}</h2><button className="quiet" disabled={busy} onClick={()=>void act(refresh)}>Refresh orders</button>
 {earn&&<p>Simulated delivered earnings: {money(earn.delivered_paise)} · Pending: {money(earn.pending_paise)} · Cancelled: {money(earn.cancelled_paise)}</p>}
 {error&&<p role="alert" className="alert">{error}</p>}{notice&&<p role="status" className="notice">{notice}</p>}
 {showingNewest&&updatesDelayed&&<p role="status">Could not check for updates. Use Refresh orders to try again.</p>}
 {!ordersLoaded&&!error&&<p role="status">Loading orders…</p>}{ordersLoaded&&!orders.length&&<p>No orders yet.</p>}
 {orders.map((o,index)=>{
  const step=orderStages.findIndex(stage=>stage.status===o.status);
  const stage=orderStages[step];
  const next=stage?.farmerAction?orderStages[step+1]:undefined;
  const onHold=o.dispute!=null&&o.dispute.status!=='resolved';
  const updatedAt=o.events?.at(-1)?.created_at??o.created_at;
  return <article key={o.id} className="panel direct-order-card">
  <div className="order-tracking-header">
   <div><h3>Order #{o.id.slice(0,8)} · {o.seller_name}</h3>
    <p>Latest delivery milestone <time dateTime={updatedAt}>{orderTime.format(new Date(updatedAt))} IST</time></p>
   </div>
   <strong className="tag" data-order-status={o.status}>{stage?.label??(o.status==='cancelled'?'Cancelled':'Status unavailable')}</strong>
  </div>
  <div className="order-tracking-grid">
   <div className="order-tracking-main">
    {stage&&<p className="order-tracking-next" data-issue-hold={onHold}>{orderNextStep(stage,farmer,o.dispute)}</p>}
    {onHold&&o.status==='arrived'&&<p>Receipt confirmation is paused while this issue is open.</p>}
    {onHold&&o.status==='delivered'&&<p>Ratings are paused while this issue is open.</p>}
  {o.dispute&&<p role={onHold?'status':undefined}>Order issue {o.dispute.status==='open'?'awaiting farmer response':o.dispute.status==='responded'?'awaiting customer decision':'resolved'}: {orderIssueLabels[o.dispute.category]}.</p>}
  {o.dispute?.last_activity_at&&<p>Issue updated <time dateTime={o.dispute.last_activity_at}>{orderTime.format(new Date(o.dispute.last_activity_at))} IST</time></p>}
  {o.dispute&&<p>{o.dispute.details}</p>}
  {o.dispute?.resolution&&<p>Farmer response: {o.dispute.resolution}</p>}
  {(o.lines??[]).map(l=><div key={l.id}><p>{l.crop} · {l.quantity_kg} kg · {money(l.gross_paise)}</p>{l.stars!==null?<p>Verified buyer rating: {l.stars}/5</p>:!farmer&&!onHold&&o.status==='delivered'&&<form onSubmit={e=>{e.preventDefault();const stars=Number(new FormData(e.currentTarget).get('stars'));void act(async()=>{await rpc('v2_review',{p_line:l.id,p_stars:stars});await refresh()})}}><label>Rate after using the produce<select name="stars" required defaultValue=""><option value="" disabled>Choose rating</option>{[5,4,3,2,1].map(n=><option key={n} value={n}>{n} stars</option>)}</select></label><button disabled={busy}>Submit verified review</button></form>}</div>)}
 {farmer&&next&&<button disabled={busy} onClick={()=>transition(o.id,next.status)}>{stage.farmerAction}</button>}{!farmer&&!onHold&&o.status==='arrived'&&<button disabled={busy} onClick={()=>{if(confirm('Confirm you have received the produce?'))transition(o.id,'delivered')}}>Confirm receipt</button>}{(farmer?['pending','accepted','packed']:['pending','accepted']).includes(o.status)&&<button className="quiet" disabled={busy} onClick={()=>{if(confirm('Cancel this order and restore its stock?'))transition(o.id,'cancelled')}}>Cancel order</button>}{!farmer&&!o.dispute&&['dispatched','arrived','delivered'].includes(o.status)&&<details>
  <summary>Report an order issue</summary>
  <form className="commerce" onSubmit={e=>{e.preventDefault();const fields=new FormData(e.currentTarget);void act(async()=>{
   await rpc('v2_open_order_dispute',{p_order:o.id,p_category:fields.get('category'),p_details:fields.get('details')});
   await refresh();
   setNotice('Order issue sent for review.');
  })}}>
   <label htmlFor={'issue-category-'+o.id}>Issue</label>
   <select id={'issue-category-'+o.id} name="category" required defaultValue=""><option value="" disabled>Choose an issue</option>{Object.entries(orderIssueLabels).map(([key,label])=><option key={key} value={key}>{label}</option>)}</select>
   <label>What happened?<textarea name="details" minLength={5} maxLength={500} required aria-describedby={'issue-help-'+o.id}/></label>
   <p id={'issue-help-'+o.id}>Include only details about this order. Leave out contact and payment information.</p>
   <button disabled={busy}>Send order issue</button>
  </form>
 </details>}
 {farmer&&o.dispute?.status==='open'&&<form className="commerce" onSubmit={event=>respondToIssue(event,o.id)}>
  <label>Response to customer<textarea name="response" minLength={5} maxLength={300} required/></label>
  <button disabled={busy}>Send proposed resolution</button>
 </form>}
 {!farmer&&o.dispute?.status==='responded'&&<div className="actions">
  <button disabled={busy} onClick={()=>decideResponse(o,true)}>Accept resolution</button>
  <button className="quiet" disabled={busy} onClick={()=>decideResponse(o,false)}>Ask farmer to respond again</button>
 </div>}
   </div>
   <div className="order-tracking-side">
    {(stage||o.status==='cancelled')&&<DeliveryTimeline order={o} current={step} initiallyOpen={index===0}/>}
    <div className="order-tracking-facts">
     <span>Total</span><strong>{money(o.gross_paise)}</strong>
     {farmer&&<><span>Farmer share</span><strong>{money(o.farmer_paise)}</strong></>}
     <p>{paymentStatusLabels[o.payment_status]??'Demo payment status unavailable'}</p>
     {o.address&&<><span>Delivery address</span><p>{o.address}</p></>}
    </div>
   </div>
  </div>
 </article>})}
 {(cursors.length>1||more)&&<nav className="actions" aria-label="Order history pages">
  <button className="quiet" disabled={busy||cursors.length===1} onClick={()=>void act(()=>showPage(cursors.slice(0,-1)))}>Newer orders</button>
  <span>Page {cursors.length}</span>
  <button className="quiet" disabled={busy||!more} onClick={()=>void act(()=>showPage([...cursors,orders.at(-1)!]))}>Older orders</button>
 </nav>}
 </section>
}
