import React,{useEffect,useRef,useState} from 'react';
import {client,result} from './api';
import {DirectOrders} from './v2-market';
import {ProducePhoto} from './produce-photo';
type Lot={lot_id:string;crop:string;grade:string;harvest_date:string;price_paise_per_kg:number;total_kg:number;available_kg:number;reserved_kg:number;delivered_kg:number;published:boolean;photo_path:string|null};
type Seller={id:string;display_name:string};
type Publication={
 p_request:string;
 p_crop:string;
 p_grade:string;
 p_date:string;
 p_price:number;
 p_quantity:number;
 p_photo:string|null;
};
type SavedPublication={sellerId:string;details:Publication};
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const money=(paise:number)=>new Intl.NumberFormat('en-IN',{style:'currency',currency:'INR'}).format(paise/100);
const harvestCalendar=new Intl.DateTimeFormat('en-IN',{timeZone:'Asia/Kolkata',year:'numeric',month:'2-digit',day:'2-digit'});
function day(){
 const parts=Object.fromEntries(harvestCalendar.formatToParts().map(part=>[part.type,part.value]));
 return [parts.year,parts.month,parts.day].join('-');
}
const photoExtensions:Record<string,string>={'image/jpeg':'jpg','image/png':'png','image/webp':'webp'};
function restorePublication(storageKey:string):SavedPublication|null{
 try{
  const saved=JSON.parse(sessionStorage.getItem(storageKey)??'null');
  const details=saved?.details;
  if(typeof saved?.sellerId!=='string'||!uuid.test(saved.sellerId)||
   typeof details?.p_request!=='string'||!uuid.test(details.p_request)||
   typeof details.p_crop!=='string'||!details.p_crop||details.p_crop.length>100||
   !['A','B','C'].includes(details.p_grade)||
   typeof details.p_date!=='string'||!/^\d{4}-\d{2}-\d{2}$/.test(details.p_date)||
   !Number.isSafeInteger(details.p_price)||details.p_price<1||details.p_price>2147483647||
   !Number.isFinite(details.p_quantity)||details.p_quantity<.001||details.p_quantity>10000)return null;
  const {p_request,p_crop,p_grade,p_date,p_price,p_quantity,p_photo}=details;
  if(p_photo!==null&&!Object.values(photoExtensions).some(ext=>p_photo===saved.sellerId+'/'+p_request+'.'+ext))return null;
  return {sellerId:saved.sellerId,details:{p_request,p_crop,p_grade,p_date,p_price,p_quantity,p_photo}};
 }catch{return null}
}
async function prepareUploadPhoto(file:File){
 const bytes=new Uint8Array(await file.slice(0,12).arrayBuffer());
 const matchesType=file.type==='image/jpeg'?[255,216,255].every((value,i)=>bytes[i]===value):
  file.type==='image/png'?[137,80,78,71,13,10,26,10].every((value,i)=>bytes[i]===value):
  String.fromCharCode(...bytes.slice(0,4))==='RIFF'&&String.fromCharCode(...bytes.slice(8,12))==='WEBP';
 if(!matchesType)throw new Error('This file does not match its image type. Choose another photo.');
 const url=URL.createObjectURL(file);
 try{
  const image=new Image();
  image.src=url;
  await image.decode().catch(()=>{throw new Error('This photo could not be opened. Choose another image.');});
  if(file.type!=='image/webp')return file;
  // WhatsApp image cards accept JPEG or PNG. Keep WebP as an input format.
  const scale=Math.min(1,1600/Math.max(image.naturalWidth,image.naturalHeight));
  const canvas=document.createElement('canvas');
  canvas.width=Math.max(1,Math.round(image.naturalWidth*scale));
  canvas.height=Math.max(1,Math.round(image.naturalHeight*scale));
  const context=canvas.getContext('2d',{alpha:false});
  if(!context)throw new Error('Could not prepare the WebP photo');
  context.fillStyle='#fff';
  context.fillRect(0,0,canvas.width,canvas.height);
  context.drawImage(image,0,0,canvas.width,canvas.height);
  const converted=await new Promise<Blob|null>(resolve=>canvas.toBlob(resolve,'image/jpeg',0.88));
  if(!converted||converted.type!=='image/jpeg'||!converted.size||converted.size>5242880){
   throw new Error('Could not prepare the WebP photo');
  }
  return new File([converted],'crop-photo.jpg',{type:converted.type});
 }finally{
  URL.revokeObjectURL(url);
 }
}
export function FarmerWorkspace({displayName,uid}:{displayName:string;uid:string}){
 const [seller,setSeller]=useState<Seller|null>(null),[lots,setLots]=useState<Lot[]>([]),[busy,setBusy]=useState(false),[loadState,setLoadState]=useState<'loading'|'ready'|'failed'>('loading'),[error,setError]=useState(''),[notice,setNotice]=useState('');
 const [section,setSection]=useState<'publish'|'inventory'|'orders'>('publish');
 const inventoryPanel=useRef<HTMLElement>(null);
 const [inventorySyncDelayed,setInventorySyncDelayed]=useState(false);
 const mounted=useRef(false),lock=useRef(false);
 const draft=useRef<{signature:string;request:string;path:string|null;uploaded:boolean;file:File|null;uploadFile:File|null}|null>(null);
 const [photo,setPhoto]=useState<File|null>(null);
 const storageKey='agriconnect:publication:'+uid;
 const [savedPublication,setSavedPublication]=useState(()=>restorePublication(storageKey));
 const recovered=savedPublication?.sellerId===seller?.id?savedPublication:null;
 async function refresh(){
  const [s,l]=await Promise.all([result(client().rpc('v2_my_seller')),result(client().rpc('v2_my_inventory'))]);
  if(mounted.current){setSeller((s as Seller[]|null)?.[0]??null);setLots((l??[]) as Lot[]);setLoadState('ready');setInventorySyncDelayed(false)}
 }
 async function refreshAfterSave(){
  try{await refresh()}
  catch{if(mounted.current)setInventorySyncDelayed(true)}
 }
 async function loadWorkspace(){
  try{await refresh()}catch{
   if(mounted.current)setLoadState('failed');
   throw new Error('Could not load your farm workspace. Try again.');
  }
 }
 useEffect(()=>{mounted.current=true;void act(loadWorkspace);return()=>{mounted.current=false}},[]);
 useEffect(()=>{
  if(section!=='inventory'||busy||loadState!=='ready'||!seller)return;
  const controller=new AbortController();
  const {signal}=controller;
  let pending=false;
  function canRefresh(){
   if(signal.aborted||lock.current||document.visibilityState!=='visible')return false;
   const forms=inventoryPanel.current?.querySelectorAll('form')??[];
   return Array.from(forms).every(form=>{
    if(form.contains(document.activeElement))return false;
    return Array.from(form.querySelectorAll('input')).every(input=>
     input.type==='checkbox'?input.checked===input.defaultChecked:input.value===input.defaultValue
    );
   });
  }
  async function syncInventory(){
   if(pending||!canRefresh())return;
   pending=true;
   try{
    await assertSession();
    if(!canRefresh())return;
    const inventory=await result(client().rpc('v2_my_inventory').abortSignal(signal));
    if(!canRefresh())return;
    setLots((inventory??[]) as Lot[]);
    setInventorySyncDelayed(false);
   }catch{
    if(canRefresh())setInventorySyncDelayed(true);
   }finally{
    pending=false;
   }
  }
  const timer=window.setInterval(syncInventory,30_000);
  window.addEventListener('focus',syncInventory);
  window.addEventListener('online',syncInventory);
  document.addEventListener('visibilitychange',syncInventory);
  return ()=>{
   controller.abort();
   window.clearInterval(timer);
   window.removeEventListener('focus',syncInventory);
   window.removeEventListener('online',syncInventory);
   document.removeEventListener('visibilitychange',syncInventory);
  };
 },[uid,section,busy,loadState,seller?.id]);
 async function assertSession(){const {data,error}=await client().auth.getSession();if(!mounted.current||error||data.session?.user.id!==uid)throw new Error('Account changed. Sign in again.');}
 function clearPublication(){
  draft.current=null;
  try{sessionStorage.removeItem(storageKey)}catch{/* Browser storage may be unavailable. */}
  if(mounted.current)setSavedPublication(null);
 }
 function checkPublicationError(error:{code:string;message:string}|null){
  if(error?.code==='PZ001'){
   clearPublication();
   throw new Error(recovered?'The saved photo expired. Enter the produce details again to publish a fresh copy.':'The photo upload expired. Publish again to upload a fresh copy.');
  }
  if(error)throw new Error(error.message);
 }
 async function act(fn:()=>Promise<void>){
  if(lock.current)return;lock.current=true;setBusy(true);setError('');setNotice('');
  try{await assertSession();await fn()}catch(e){if(mounted.current)setError(e instanceof Error?e.message:'Unable to complete the action. Try again.')}
  finally{lock.current=false;if(mounted.current)setBusy(false)}
 }
 function register(e:React.FormEvent<HTMLFormElement>){e.preventDefault();const fd=new FormData(e.currentTarget);void act(async()=>{
  await result(client().rpc('v2_register_seller',{p_name:String(fd.get('name')).trim()}));
  if(mounted.current){await refresh();setNotice('Your public farmer profile is saved.')}
 })}
 async function preparePhoto(request:string,path:string){
  const {data,error}=await client().rpc('v2_begin_web_photo',{p_request:request,p_extension:path.slice(path.lastIndexOf('.')+1)});
  checkPublicationError(error);
  if(data!==path)throw new Error('The photo upload could not be prepared. Try again.');
  await assertSession();
 }
 async function sendPublication(intent:SavedPublication,form?:HTMLFormElement){
  await assertSession();
  // Once the publish request can be sent, keep the exact request and uploaded path for this tab.
  try{sessionStorage.setItem(storageKey,JSON.stringify(intent))}catch{/* In-memory retries still work. */}
  const {error}=await client().rpc('v2_publish_lot',intent.details);
  if(error?.code==='P0001'&&['Invalid produce details','Photo unavailable'].includes(error.message)){
   clearPublication();
   throw new Error(error.message==='Photo unavailable'
    ?'The photo could not be attached. Choose a photo again or publish without one.'
    :'The produce details were rejected. Check them and try again.');
  }
  checkPublicationError(error);
  clearPublication();
  if(mounted.current){
   form?.reset();setPhoto(null);setSection('inventory');setNotice('Produce published directly to the marketplace.');
   await refreshAfterSave();
  }
 }
 function resumePublication(){
  if(!recovered)return;
  void act(async()=>{
   const {p_request,p_photo}=recovered.details;
   if(p_photo)await preparePhoto(p_request,p_photo);
   await sendPublication(recovered);
  });
 }
 function publish(e:React.FormEvent<HTMLFormElement>){
  e.preventDefault();const form=e.currentTarget,fd=new FormData(form);if(!seller||recovered)return;
  const crop=String(fd.get('crop')).trim(),grade=String(fd.get('grade')),date=String(fd.get('date')),price=Math.round(Number(fd.get('price'))*100),qty=Number(fd.get('quantity'));
  if(!crop||!Number.isSafeInteger(price)||price<1||price>2147483647||!Number.isFinite(qty)||qty<.001||qty>10000||Math.abs(qty*1000-Math.round(qty*1000))>1e-6||date>day()){setError('Enter valid produce, quantity, price and harvest date.');return}
  const file=photo;
  if(file&&(!Object.hasOwn(photoExtensions,file.type)||file.size>5242880||!file.size)){setError('Choose a JPG, PNG or WebP image up to 5 MB.');return}
  const signature=JSON.stringify([seller.id,crop,grade,date,price,qty]);
  if(draft.current&&(draft.current.signature!==signature||draft.current.file!==file)){setError('Resolve your previous publication attempt before changing details. Retry with the original details.');return}
  void act(async()=>{
   if(!draft.current){
    const uploadFile=file?await prepareUploadPhoto(file):null;
    await assertSession();
    const request=crypto.randomUUID();
    const ext=uploadFile?photoExtensions[uploadFile.type]:null;
    draft.current={signature,request,path:ext?seller.id+'/'+request+'.'+ext:null,uploaded:false,file,uploadFile};
   }
   const attempt=draft.current;
   const {uploadFile}=attempt;
   if(uploadFile&&attempt.path)await preparePhoto(attempt.request,attempt.path);
   if(uploadFile&&attempt.path&&!attempt.uploaded){
    const bucket=client().storage.from('v2-produce-photos');
    const {error:uploadError}=await bucket.upload(attempt.path,uploadFile,{contentType:uploadFile.type,upsert:false});
    if(uploadError){
     // An ambiguous upload can have succeeded; confirm the existing immutable object.
     const {data,error:readError}=await bucket.download(attempt.path);
     const original=new Uint8Array(await uploadFile.arrayBuffer());
     if(readError||!data||data.size!==uploadFile.size||!new Uint8Array(await data.arrayBuffer()).every((b,i)=>b===original[i]))throw new Error('Photo upload not confirmed. Retry with the same file.');
    }
    attempt.uploaded=true;
   }
   await sendPublication({sellerId:seller.id,details:{p_crop:crop,p_grade:grade,p_date:date,p_price:price,p_quantity:qty,p_request:attempt.request,p_photo:attempt.path}},form);
  })
 }
 function changeListing(e:React.FormEvent<HTMLFormElement>,lot:Lot){
  e.preventDefault();const fd=new FormData(e.currentTarget);const price=Math.round(Number(fd.get('price'))*100);
  if(!Number.isSafeInteger(price)||price<1||price>2147483647){setError('Enter a valid positive price.');return}
  const published=fd.get('published')==='yes';
  void act(async()=>{
   const saved=await result(client().rpc('v2_save_listing',{
    p_id:lot.lot_id,p_price:price,p_published:published,
    p_old_price:lot.price_paise_per_kg,p_old_published:lot.published
   }));
   if(!mounted.current)return;
   if(!saved){
    await refreshAfterSave();
    throw new Error('This listing changed elsewhere. Review the latest price and visibility before saving again.');
   }
   setLots(current=>current.map(item=>item.lot_id===lot.lot_id
    ?{...item,price_paise_per_kg:price,published}
    :item));
   setNotice('Listing updated.');
   await refreshAfterSave();
  })
 }
 return <section className="v2-farmer">
 <div className="sectionhead"><div><span className="eyebrow">YOUR FARM · YOUR BUSINESS</span><h1>My farm</h1><p>Set your price. Publish your harvest. Sell directly to customers.</p></div></div>
 {error&&<p role="alert" className="alert">{error}</p>}{notice&&<p role="status" className="notice">{notice}</p>}
 {loadState==='loading'&&!error?<p role="status">Loading farm workspace…</p>:loadState!=='ready'?<button className="quiet" disabled={busy} onClick={()=>void act(loadWorkspace)}>Retry farm workspace</button>:<><section className="panel"><h2>Public farmer identity</h2><form onSubmit={register}><label>Farmer name shown to customers<input name="name" key={seller?.id??'new'} defaultValue={seller?.display_name??displayName} required maxLength={100}/></label><p>Only your public seller name and produce information are displayed in the catalogue.</p><button disabled={busy}>{seller?'Save seller name':'Create seller profile'}</button></form></section>
 {seller&&<><div className="stats"><div><small>Listings</small><b>{lots.length}</b></div><div><small>Available kg</small><b>{lots.reduce((n,l)=>n+Number(l.available_kg),0).toLocaleString('en-IN',{maximumFractionDigits:3})}</b></div><div><small>Published</small><b>{lots.filter(l=>l.published&&l.available_kg>0).length}</b></div></div>
 <div className="category-tabs" role="group" aria-label="Farmer dashboard sections"><button aria-pressed={section==='publish'} className={section==='publish'?'active':'quiet'} onClick={()=>setSection('publish')} disabled={busy}>Publish produce</button><button aria-pressed={section==='inventory'} className={section==='inventory'?'active':'quiet'} onClick={()=>{setSection('inventory');void act(refresh)}} disabled={busy}>My inventory</button><button aria-pressed={section==='orders'} className={section==='orders'?'active':'quiet'} onClick={()=>setSection('orders')} disabled={busy}>Customer orders</button><button className="quiet" disabled={busy} onClick={()=>void act(refresh)}>Refresh</button></div>
 <section hidden={section!=='publish'} className="panel"><h2>Publish a harvest</h2>
 {recovered?<div>
  <p>A publication request is still pending for {recovered.details.p_crop} ({recovered.details.p_quantity} kg).</p>
  <button type="button" onClick={resumePublication} disabled={busy}>Resume publication</button>
 </div>:<form onSubmit={publish}><label>Crop name<input name="crop" required maxLength={100}/></label><label>Harvest date<input name="date" type="date" defaultValue={day()} max={day()} required/></label><label>Quantity (kg)<input name="quantity" type="number" min=".001" max="10000" step=".001" required/></label><label>Farmer-declared grade<select name="grade"><option>A</option><option>B</option><option>C</option></select></label><label>Price (₹/kg)<input name="price" type="number" min=".01" max="21474836.47" step=".01" required/></label><label>Actual produce photo (optional)<input type="file" accept="image/jpeg,image/png,image/webp" onChange={e=>setPhoto(e.target.files?.[0]??null)} disabled={busy}/></label><label className="checkline"><input type="checkbox" required/>I own this produce and confirm these details are accurate.</label><button disabled={busy}>Publish directly</button></form>}</section>
 {section==='orders'&&<DirectOrders uid={uid} farmer={true}/>}{section==='inventory'&&<section className="panel" ref={inventoryPanel}><h2>My inventory</h2>{inventorySyncDelayed&&<p role="status">Could not check for inventory updates. Use Refresh to try again.</p>}{lots.length===0&&!inventorySyncDelayed?<p>No produce published yet.</p>:lots.map(lot=><article className="item inventory-listing" key={lot.lot_id}><ProducePhoto lotId={lot.lot_id} crop={lot.crop} alt={lot.crop+' produce photo'} hasPhoto={!!lot.photo_path} path={lot.photo_path??undefined}/><div><h3>{lot.crop}</h3><p>{money(lot.price_paise_per_kg)}/kg · Declared grade {lot.grade}</p><p>{lot.available_kg} kg available · {lot.reserved_kg} kg reserved · {lot.delivered_kg} kg delivered</p><form key={lot.price_paise_per_kg+":"+lot.published} onSubmit={e=>changeListing(e,lot)}><label>Price (₹/kg)<input name="price" type="number" min=".01" max="21474836.47" step=".01" defaultValue={lot.price_paise_per_kg/100} required/></label><label className="checkline"><input type="checkbox" name="published" value="yes" defaultChecked={lot.published}/>Visible in marketplace</label><button disabled={busy}>Save listing</button></form></div></article>)}</section>}
 </>}</>}
 </section>
}
