import {chromium} from 'playwright';
import {spawn} from 'node:child_process';
import assert from 'node:assert/strict';
const origin='http://127.0.0.1:4182',host='https://v2-buy-test.supabase.co';
const server=spawn(process.execPath,['node_modules/vite/bin/vite.js','--host','127.0.0.1','--port','4182','--strictPort'],{env:{...process.env,VITE_AGRICONNECT_V2_PREVIEW:'true',VITE_WA_DIRECT_INVITE_ENABLED:'false',VITE_SUPABASE_URL:host,VITE_SUPABASE_PUBLISHABLE_KEY:'sb_publishable_mock_only'},stdio:'ignore'});
const uid='08200000-0000-4000-8000-000000000001';
const user={id:uid,aud:'authenticated',role:'authenticated',email:'buyer@example.invalid',app_metadata:{provider:'email'},user_metadata:{},created_at:new Date().toISOString()};
const token=[Buffer.from(JSON.stringify({alg:'HS256',typ:'JWT'})).toString('base64url'),Buffer.from(JSON.stringify({sub:uid,role:'authenticated',exp:Math.floor(Date.now()/1000)+3600})).toString('base64url'),'mock-signature'].join('.');
const session={access_token:token,refresh_token:'mock-refresh',token_type:'bearer',expires_in:3600,expires_at:Math.floor(Date.now()/1000)+3600,user};
const products=[{lot_id:'08200000-0000-4000-8000-000000000011',seller_id:'08200000-0000-4000-8000-000000000021',seller_name:'Farm A',crop:'Tomatoes',declared_grade:'A',price_paise_per_kg:3000,available_kg:10,has_photo:false},{lot_id:'08200000-0000-4000-8000-000000000012',seller_id:'08200000-0000-4000-8000-000000000022',seller_name:'Farm B',crop:'Carrots',declared_grade:'A',price_paise_per_kg:4000,available_kg:10,has_photo:false}];
const listings=[
 ...products,
 ...Array.from({length:49},(_,i)=>({...products[0],lot_id:'lot-'+String(i).padStart(2,'0'),crop:'Demo lot '+i,has_photo:i===20})),
 {...products[0],lot_id:'zz-rare',seller_name:'Hill Farm',crop:'Dragon fruit',declared_grade:'B'}
];
const demoTime='2026-11-28T00:00:00.123456+00:00';
const oldOrders=Array.from({length:24},(_,i)=>({
 id:'old-'+String(i).padStart(2,'0'),created_at:'2026-11-26T00:00:00+00:00',
 seller_name:'Earlier farm',status:'delivered',address:null,gross_paise:100,
 payment_status:'simulated_paid',lines:[]
}));
let browser,cart={revision:0,lines:[]},orders=[],checkoutCalls=[],unexpected=[];
const photoPath='/object/sign/v2-produce-photos/farm/photo.png';
let photoLookups=0,photoSigns=0,photoLookupFailures=2;
let failCatalogueLoad=true;
let failCatalogueRequest=false;
let failOrderHistory=false;
let orderHistoryReads=0;
let cartReads=0;
let failCartRead=false;
let waStatus={status:'unlinked'};
let linkingAttempts=0;
const linkingCodes=['11111111-0000-4000-8000-000000000001','11111111-0000-4000-8000-000000000002'];
try{
 for(let i=0;i<60;i++){try{if((await fetch(origin)).ok)break}catch{}await new Promise(r=>setTimeout(r,200))}
 browser=await chromium.launch({headless:true});const page=await browser.newPage({viewport:{width:390,height:844},reducedMotion:'reduce',timezoneId:'America/Los_Angeles'});
 await page.clock.install();
 const errors=[];page.on('pageerror',e=>errors.push(e.message));
 const png=Buffer.from(await page.evaluate(()=>document.createElement('canvas').toDataURL().split(',')[1]),'base64');
 await page.addInitScript(s=>localStorage.setItem('sb-v2-buy-test-auth-token',JSON.stringify(s)),session);
 await page.route(host+'/**',async route=>{
 const req=route.request(),p=new URL(req.url()).pathname;
 const send=(body,status=200)=>route.fulfill({status,contentType:'application/json',headers:{'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'GET,POST,OPTIONS'},body:JSON.stringify(body)});
 if(req.method()==='OPTIONS')return send({});
 if(p==='/auth/v1/user')return send(user);
 if(p==='/auth/v1/logout')return route.fulfill({status:204,headers:{'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'GET,POST,OPTIONS'}});
 if(p.endsWith('/profiles'))return send({display_name:'Buyer',account_role:'customer'});
 if(p.endsWith('/rpc/wa_status'))return send(waStatus);
 if(p.endsWith('/rpc/wa_begin')){
  const expires_at=new Date(Date.now()+600000+linkingAttempts*15_000).toISOString();
  waStatus={status:'pending',last4:'0001',expires_at};
  return send({code:linkingCodes[linkingAttempts++],expires_at});
 }
 if(p.endsWith('/rpc/v2_photo_path')){
  assert.deepEqual(req.postDataJSON(),{p_id:'lot-20'});
  photoLookups++;
  if(photoLookupFailures>0){photoLookupFailures--;return send({message:'Network issue'},503)}
  return send('farm/photo.png');
 }
 if(p==='/storage/v1'+photoPath){
  if(req.method()==='POST'){
   photoSigns++;
   return send({signedURL:photoPath+'?token=signed-'+photoSigns});
  }
  if(new URL(req.url()).searchParams.get('token')==='signed-1')return send({message:'Expired link'},403);
  return route.fulfill({status:200,contentType:'image/png',body:png});
 }
 if(p.endsWith('/rpc/v2_search_catalogue')){
  if(failCatalogueLoad||failCatalogueRequest){failCatalogueLoad=false;failCatalogueRequest=false;return send({message:'Network issue'},503)}
  const b=req.postDataJSON();
  return send(listings.filter(row=>(!b.p_after||row.lot_id>b.p_after)&&(!b.p_grade||row.declared_grade===b.p_grade)&&
   (row.crop+' '+row.seller_name).toLowerCase().includes(b.p_query.toLowerCase())).slice(0,b.p_limit));
 }
 if(p.endsWith('/rpc/v2_cart')){cartReads++;return failCartRead?send({message:'Cart connection lost'},503):send(cart)}
 if(p.endsWith('/rpc/v2_cart_set')){const b=req.postDataJSON();if(b.p_revision!==cart.revision)return send({code:'P0001',message:'Cart changed; refresh'},400);const product=products.find(x=>x.lot_id===b.p_lot);assert.ok(product);if(b.p_price!==product.price_paise_per_kg&&b.p_qty)return send({code:'P0001',message:'Stock or price changed; refresh'},400);cart.lines=cart.lines.filter(x=>x.lot_id!==b.p_lot);if(b.p_qty)cart.lines.push({...product,quantity_kg:b.p_qty,quoted_price:b.p_price,current_price:b.p_price,published:true});cart.revision++;return send(null)}
 if(p.endsWith('/rpc/v2_checkout')){
  const b=req.postDataJSON();
  checkoutCalls.push(b);
  if(checkoutCalls.length>1){assert.deepEqual(b,checkoutCalls[0]);failCartRead=true;return send('checkout-test');}
  assert.equal(cart.lines.length,2);assert.equal(b.p_revision,cart.revision);assert.equal(b.p_address,'Demo test address');
  assert.equal(cart.lines[0].quantity_kg,1.5);
  orders=cart.lines.map((x,i)=>({id:'order-'+(i+1),created_at:demoTime,order_support_available:true,status:i===0?'pending':'arrived',seller_name:x.seller_name,address:b.p_address,gross_paise:x.quantity_kg*x.quoted_price,farmer_paise:x.quantity_kg*x.quoted_price,platform_paise:0,payment_status:'simulated_paid',lines:[{id:'line-'+i,crop:x.crop,quantity_kg:x.quantity_kg,gross_paise:x.quantity_kg*x.quoted_price,stars:null}]}));
  cart={revision:cart.revision+1,lines:[]};
  return route.abort('failed');
 }
 if(p.endsWith('/rpc/v2_order_history')){
  orderHistoryReads++;
  if(failOrderHistory)return send({message:'Network issue'},503);
  const b=req.postDataJSON();
  if(b.p_before){
   assert.equal(b.p_before,oldOrders[22].created_at);
   assert.equal(b.p_after_id,oldOrders[22].id);
  }
  return send([...orders,...oldOrders].filter(o=>!b.p_before||o.created_at<b.p_before||
   (o.created_at===b.p_before&&o.id>b.p_after_id)).slice(0,b.p_limit));
 }
 if(p.endsWith('/rpc/v2_transition')){const b=req.postDataJSON();assert.equal(b.p_next,'cancelled');const o=orders.find(x=>x.id===b.p_order);assert.ok(o);if(!['pending','accepted'].includes(o.status))return send({code:'P0001',message:'Transition not permitted'},400);o.status='cancelled';o.payment_status='simulated_refunded';return send(null)}
 if(p.endsWith('/rpc/v2_open_order_dispute')){
  const b=req.postDataJSON();
  assert.deepEqual(b,{p_order:'order-2',p_category:'not_received',p_details:'The produce did not arrive.'});
  orders[1].dispute={category:b.p_category,details:b.p_details,status:'open',resolution:null};
  return send(null);
 }
 if(p.endsWith('/rpc/v2_decide_order_response')){
  const decision=req.postDataJSON();
  assert.equal(decision.p_order,'order-2');
  assert.equal(decision.p_accept,true);
  if(decision.p_response!==orders[1].dispute.resolution)return send({
   code:'P0001',message:'The farmer’s response has changed. Refresh this order.'
  },400);
  orders[1].dispute.status='resolved';
  return send(null);
 }
 unexpected.push(p);return send([]);
 });
 await page.goto(origin);await page.getByRole('heading',{name:'Fresh from our farmers',exact:true}).waitFor();
 await page.getByText('Could not load the marketplace. Try again.',{exact:true}).waitFor();
 assert.equal(await page.getByText('No produce currently available.',{exact:true}).count(),0);
 await page.getByRole('button',{name:'Retry marketplace'}).click();
 await page.getByRole('heading',{name:'Tomatoes',exact:true}).waitFor();
 for(const width of [320,390,768,1280]){await page.setViewportSize({width,height:844});assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),'Overflow '+width)}
 await page.setViewportSize({width:390,height:844});
 const photoListing=page.getByRole('heading',{name:'Demo lot 20',exact:true});
 await photoListing.waitFor();
 assert.equal(photoLookups,0);
 await photoListing.scrollIntoViewIfNeeded();
 const photoCard=photoListing.locator('..');
 await photoCard.getByText('Photo unavailable · illustration').waitFor();
 const reconnectPhoto=page.waitForResponse(response=>response.url().endsWith('/rpc/v2_photo_path')&&response.status()===503,{timeout:5000});
 await page.evaluate(()=>window.dispatchEvent(new Event('online')));
 await reconnectPhoto;
 await photoCard.getByRole('button',{name:'Retry photo'}).click({timeout:5000});
 const photo=page.getByRole('img',{name:'Demo lot 20 from Farm A'});
 await photo.waitFor();
 await page.waitForFunction(()=>document.querySelector('img[alt="Demo lot 20 from Farm A"]')?.naturalWidth>0);
 assert.equal(photoSigns,2);
 assert.equal(await photo.getAttribute('src'),host+'/storage/v1'+photoPath+'?token=signed-2');
 const rare=page.getByRole('heading',{name:'Dragon fruit',exact:true});
 assert.equal(await rare.count(),0,'Later listing should require search or pagination');
 const gradeFilter=page.getByRole('combobox',{name:/^Declared grade/});
 failCatalogueRequest=true;
 await gradeFilter.selectOption('B');
 await page.getByRole('button',{name:'Search',exact:true}).click();
 await page.getByText('The search could not load. Showing the previous results.',{exact:true}).waitFor({timeout:5000});
 assert.equal(await page.getByRole('heading',{name:'Tomatoes',exact:true}).count(),1);
 await page.getByRole('button',{name:'Retry search',exact:true}).click();
 await rare.waitFor();
 assert.equal(await page.getByRole('heading',{name:'Tomatoes',exact:true}).count(),0,'Grade filter includes matching listings beyond the first unfiltered page');
 await gradeFilter.selectOption('A');
 await page.getByRole('button',{name:'Search',exact:true}).click();
 await rare.waitFor({state:'detached'});
 const lastGradeA=page.getByRole('heading',{name:'Demo lot 48',exact:true});
 assert.equal(await lastGradeA.count(),0);
 failCatalogueRequest=true;
 await page.getByRole('button',{name:'Load more',exact:true}).click();
 await page.getByRole('button',{name:'Retry loading more',exact:true}).click({timeout:5000});
 await lastGradeA.waitFor();
 assert.equal(await rare.count(),0,'The next page must retain the active grade');
 await page.getByRole('button',{name:'Clear filters'}).click();
 await page.getByLabel('Search produce or farmer').fill('Hill Farm');
 await page.getByRole('button',{name:'Search',exact:true}).click();
 await rare.waitFor();
 assert.equal(await page.getByRole('heading',{name:'Tomatoes',exact:true}).count(),0);
 await page.getByRole('button',{name:'Clear filters'}).click();
 await rare.waitFor({state:'detached'});
 await page.getByRole('button',{name:'Load more',exact:true}).click();
 await rare.waitFor();
 const tomato=page.getByRole('article').filter({hasText:'Tomatoes'}).first();
 cart.lines=[{...products[0],quantity_kg:0.118,quoted_price:3000,current_price:3000,published:true}];
 cart.revision++;
 await page.evaluate(()=>window.dispatchEvent(new Event('focus')));
 await page.getByRole('button',{name:'Cart (1)',exact:true}).waitFor({timeout:5000});
 await tomato.getByRole('button',{name:'Add to cart'}).click();
 await page.getByText('Cart updated.',{exact:true}).waitFor();
 assert.equal(cart.lines[0].quantity_kg,1.118);
 cart.lines[0].quantity_kg=11;
 cart.revision++;
 await page.getByRole('button',{name:'Marketplace',exact:true}).click();
 assert.equal(await tomato.getByRole('button',{name:'Stock limit reached'}).isDisabled({timeout:5000}),true);
 cart.lines=[];cart.revision++;
 await page.getByRole('button',{name:'Marketplace',exact:true}).click();
 await page.getByLabel('Search produce or farmer').fill('Tomatoes');
 await page.getByRole('button',{name:'Search',exact:true}).click();
 await page.getByRole('heading',{name:'Carrots',exact:true}).waitFor({state:'detached'});
 cart.lines=[{...products[0],quantity_kg:2,quoted_price:3000,current_price:3000,published:true}];
 cart.revision++;
 await tomato.getByRole('button',{name:'Add to cart'}).click();
 await page.getByRole('alert').filter({hasText:'Your cart changed in another session'}).waitFor({timeout:5000});
 await page.getByRole('button',{name:'Cart (1)',exact:true}).waitFor();
 assert.equal(cart.lines[0].quantity_kg,2,'The rejected add must not be replayed');
 products[0].price_paise_per_kg=3500;
 await tomato.getByRole('button',{name:'Add to cart'}).click();
 await page.getByRole('alert').filter({hasText:'Stock or price changed'}).waitFor();
 await tomato.getByText("₹35.00/kg",{exact:true}).waitFor();
 assert.equal(await page.getByRole('heading',{name:'Carrots',exact:true}).count(),0,'Keep the current search after a conflict');
 assert.equal(cart.lines[0].quantity_kg,2);
 products[0].price_paise_per_kg=1;
 products[0].available_kg=0.499;
 await page.getByRole('button',{name:'Search',exact:true}).click();
 await tomato.getByText('Minimum order is 0.5 kg at this price.').waitFor({timeout:5000});
 assert.equal(await tomato.getByRole('button',{name:'Below minimum weight'}).isDisabled(),true);
 products[0].available_kg=0.5;
 await page.getByRole('button',{name:'Search',exact:true}).click();
 await tomato.getByText('0.5 kg available',{exact:true}).waitFor();
 // Empty the cart through the other channel so the minimum applies to a fresh add.
 cart.lines=[];cart.revision++;
 await page.evaluate(()=>window.dispatchEvent(new Event('online')));
 await page.getByRole('button',{name:'Cart (0)',exact:true}).waitFor();
 await tomato.getByRole('button',{name:'Add to cart'}).click();
 await page.getByText('Cart updated.',{exact:true}).waitFor();
 assert.equal(cart.lines[0].quantity_kg,0.5);
 await page.getByRole('button',{name:'Cart (1)',exact:true}).click();
 const minimumInput=page.getByRole('heading',{name:'Your shared cart'}).locator('..').getByLabel('Quantity (kg)');
 assert.equal(await minimumInput.getAttribute('min'),'0.5');
 await minimumInput.fill('0.499');
 assert.equal(await minimumInput.evaluate(input=>input.validity.rangeUnderflow),true);
 await page.getByText(/Produce subtotal: .*0.01/).waitFor();
 products[0].available_kg=10;
 products[0].price_paise_per_kg=3000;
 cart.lines=[];cart.revision++;
 await page.getByRole('button',{name:'Marketplace',exact:true}).click();
 await page.getByRole('button',{name:'Clear filters'}).click();
 for(const crop of ['Tomatoes','Carrots']){await page.locator('article').filter({has:page.getByRole('heading',{name:crop,exact:true})}).getByRole('button',{name:'Add to cart'}).click();await page.getByText('Cart updated.',{exact:true}).waitFor();}
 const customerNav=page.getByRole('group',{name:'Customer dashboard sections'});
 assert.equal(await customerNav.getByRole('button',{name:'Marketplace',pressed:true}).count(),1);
 await customerNav.getByRole('button',{name:'Cart (2)',pressed:false}).press('Space');
 await customerNav.getByRole('button',{name:'Cart (2)',pressed:true}).waitFor();
 await page.getByRole('heading',{name:'Your shared cart'}).waitFor();
 const cartPanel=page.getByRole('heading',{name:'Your shared cart'}).locator('..');
 const tomatoQuantity=cartPanel.getByRole('article').filter({hasText:'Tomatoes'}).getByLabel('Quantity (kg)');
 const quantityDescription=await tomatoQuantity.getAttribute('aria-describedby');
 assert.equal(await page.locator('[id="'+quantityDescription+'"]').innerText(),'Tomatoes');
 await page.waitForFunction(()=>!Array.from(document.querySelectorAll('button')).find(button=>button.textContent==='Refresh cart')?.disabled);
 Object.assign(cart.lines[0],{quantity_kg:0.285,quoted_price:2500,current_price:2500});
 cart.revision++;
 await cartPanel.getByRole('button',{name:'Refresh cart'}).click();
 await cartPanel.getByText(/Produce subtotal: .*47.13/).waitFor({timeout:5000});
 Object.assign(cart.lines[0],{quoted_price:3000,current_price:3000});
 await tomatoQuantity.fill('2.25');
 const readsWhileEditing=cartReads;
 cart.lines[0].quantity_kg=1.5;
 cart.revision++;
 await page.evaluate(()=>window.dispatchEvent(new Event('focus')));
 await page.clock.fastForward(31_000);
 assert.equal(cartReads,readsWhileEditing,'Background sync must wait while a quantity field is being edited');
 assert.equal(await tomatoQuantity.inputValue(),'2.25');
 await tomatoQuantity.blur();
 await cartPanel.getByText('Cart updated from another session.').waitFor();
 assert.equal(await tomatoQuantity.inputValue(),'1.5');

 await page.getByLabel('Demo delivery address').fill('Demo test address');
 await page.getByLabel('I confirm this demo purchase.').check();
 const confirmOrder=page.getByRole('button',{name:'Confirm demo order',exact:true});
 const consent=page.getByLabel('I confirm this demo purchase.');
 cart.lines[1].quantity_kg=2;
 cart.revision++;
 await page.evaluate(()=>window.dispatchEvent(new Event('online')));
 await cartPanel.getByText(/Produce subtotal: .*125.00/).waitFor({timeout:5000});
 assert.equal(await consent.isChecked(),false,'Confirmation must not transfer to a different shared cart');
 assert.equal(await page.getByLabel('Demo delivery address').inputValue(),'Demo test address');
 await confirmOrder.click();
 assert.equal(checkoutCalls.length,0);
 cart.lines[1].quantity_kg=1;
 cart.revision++;
 await page.evaluate(()=>window.dispatchEvent(new Event('online')));
 await cartPanel.getByText(/Produce subtotal: .*85.00/).waitFor({timeout:5000});
 await consent.check();
 await tomatoQuantity.fill('3');
 await tomatoQuantity.blur();
 assert.equal(await confirmOrder.isDisabled(),true,'Unsaved quantities must block checkout');
 cart.lines[1].quantity_kg=1.5;
 cart.revision++;
 await cartPanel.getByRole('button',{name:'Refresh cart'}).click();
 await cartPanel.getByText(/Produce subtotal: .*105.00/).waitFor({timeout:5000});
 assert.equal(await tomatoQuantity.inputValue(),'3');
 assert.equal(await confirmOrder.isDisabled(),true);
 cart.lines[1].quantity_kg=1;
 cart.revision++;
 await cartPanel.getByRole('button',{name:'Refresh cart'}).click();
 await cartPanel.getByText(/Produce subtotal: .*85.00/).waitFor({timeout:5000});
 await consent.check();
 await tomatoQuantity.fill('1.5');
 await tomatoQuantity.blur();
 assert.equal(await confirmOrder.isEnabled(),true);
 cart.lines[1].current_price+=100;
 await cartPanel.getByRole('button',{name:'Refresh cart'}).click();
 await cartPanel.getByText('Stock or price changed. Update or remove this item.').waitFor();
 assert.equal(await confirmOrder.isDisabled(),true);
 cart.lines[1].current_price=cart.lines[1].quoted_price;
 await cartPanel.getByRole('button',{name:'Refresh cart'}).click();
 await cartPanel.getByText('Stock or price changed. Update or remove this item.').waitFor({state:'detached'});
 await confirmOrder.click();
 await page.getByRole('alert').waitFor();
 const storageKey='agriconnect:checkout:'+uid;
 const saved=await page.evaluate(key=>JSON.parse(sessionStorage.getItem(key)),storageKey);
 assert.deepEqual(saved,{key:checkoutCalls[0].p_request,revision:checkoutCalls[0].p_revision});
 await page.reload();
 await page.getByText('Re-enter the same demo address to check your previous submission.').waitFor();
 await page.getByLabel('Demo delivery address').fill('Demo test address');
 await page.getByLabel('I confirm this demo purchase.').check();
 await page.getByRole('button',{name:'Retry same checkout'}).click();
 await page.getByRole('heading',{name:'My direct orders'}).waitFor();
 await page.getByRole('heading',{name:/Order #order-1/}).waitFor();
 assert.equal(checkoutCalls.length,2);assert.equal(orders.length,2);
 await page.getByText('Demo order submitted to your farmers. No money charged.').waitFor();
 await page.getByRole('button',{name:'Marketplace',exact:true}).waitFor();
 await page.waitForFunction(()=>[...document.querySelectorAll('button')].some(button=>button.textContent==='Marketplace'&&!button.disabled));
 assert.equal(await page.getByRole('alert').count(),0,'A saved order must not surface an unrelated cart error');
 await page.getByRole('button',{name:'Cart',exact:true}).click();
 await page.getByRole('alert').filter({hasText:'Cart connection lost'}).waitFor({timeout:5000});
 assert.equal(await page.getByRole('button',{name:'Confirm demo order',exact:true}).count(),0);
 failCartRead=false;
 await page.getByRole('button',{name:'Refresh cart'}).click();
 await page.getByText('Your cart is empty.',{exact:true}).waitFor();
 await page.getByRole('button',{name:'My orders',exact:true}).click();
 assert.equal(await page.evaluate(key=>sessionStorage.getItem(key),storageKey),null);
 await page.getByRole('button',{name:'Older orders',exact:true}).click();
 await page.getByRole('heading',{name:'Order #old-23 · Earlier farm'}).waitFor();
 assert.equal(await page.getByRole('heading',{name:/Order #order-1/}).count(),0);
 const readsOnOlderPage=orderHistoryReads;
 await page.clock.fastForward(31_000);
 assert.equal(orderHistoryReads,readsOnOlderPage,'Older order pages should stay in place without polling');
 await page.getByRole('button',{name:'Newer orders',exact:true}).click();
 await page.getByRole('heading',{name:/Order #order-1/}).waitFor();
 const staleOrder=page.locator('article').filter({has:page.getByRole('heading',{name:/Order #order-1/})});
 orders[0].status='packed';
 page.once('dialog',d=>d.accept());
 await staleOrder.getByRole('button',{name:'Cancel order',exact:true}).click();
 await page.getByRole('alert').filter({hasText:'This order changed before your update'}).waitFor({timeout:5000});
 assert.equal(await staleOrder.getByRole('button',{name:'Cancel order',exact:true}).count(),0);
 assert.equal(await staleOrder.locator('[data-order-status]').innerText(),'Packed');
 assert.equal(orders[0].payment_status,'simulated_paid');
 orders[0].status='pending';
 await page.getByRole('button',{name:'Refresh orders',exact:true}).click();
 page.once('dialog',d=>d.accept());
 await page.getByRole('button',{name:'Cancel order',exact:true}).first().click();
 const cancelledOrder=page.locator('article').filter({has:page.getByRole('heading',{name:/Order #order-1/})});
 await cancelledOrder.getByText('Demo refund recorded',{exact:true}).waitFor();
 for(const timestamp of await cancelledOrder.locator('time').all()){
  assert.equal(await timestamp.getAttribute('datetime'),demoTime);
  assert.match(await timestamp.innerText(),/28 Nov 2026, 5:30\s*am IST/i);
 }
 assert.equal(await cancelledOrder.locator('time').count(),2);
 assert.equal(await cancelledOrder.getByRole('list',{name:'Order timeline'}).getByText('Dispatched',{exact:true}).count(),0);
 assert.equal(orders.filter(o=>o.status==='cancelled').length,1);
 const arrivedOrder=page.locator('article').filter({has:page.getByRole('heading',{name:/Order #order-2/})});
 await arrivedOrder.getByRole('button',{name:'Confirm receipt',exact:true}).waitFor();
 await arrivedOrder.getByText('Confirm receipt once you have the produce.',{exact:true}).waitFor();
 const cancelledTimeline=cancelledOrder.locator('details.order-tracking-timeline');
 await cancelledTimeline.locator('summary').click();
 await arrivedOrder.getByText('Delivery timeline',{exact:true}).click();
 const arrivedTimeline=arrivedOrder.locator('details.order-tracking-timeline');
 orders.unshift({...oldOrders[0],id:'new-order',created_at:'2026-11-30T00:00:00Z',seller_name:'Newer farm'});
 await page.evaluate(()=>window.dispatchEvent(new Event('online')));
 await page.getByRole('heading',{name:/Newer farm/}).waitFor({timeout:5000});
 assert.equal(await cancelledTimeline.evaluate(el=>el.open),false,'Keep a closed timeline closed when a new order arrives');
 assert.equal(await arrivedTimeline.evaluate(el=>el.open),true,'Keep the timeline the customer is reading open');
 orders.shift();
 await page.evaluate(()=>window.dispatchEvent(new Event('online')));
 await page.getByRole('heading',{name:/Newer farm/}).waitFor({state:'detached',timeout:5000});
 assert.equal(await cancelledTimeline.evaluate(el=>el.open),false,'Do not reopen a closed timeline when its order moves to the top');
 assert.match(await arrivedOrder.getByRole('list',{name:'Order timeline'}).locator('[aria-current="step"]').innerText(),/Arrived/);
 await arrivedOrder.getByText('Report an order issue',{exact:true}).click();
 await arrivedOrder.getByLabel('Issue',{exact:true}).selectOption('not_received');
 await arrivedOrder.getByLabel('What happened?').fill('The produce did not arrive.');
 await arrivedOrder.getByRole('button',{name:'Send order issue'}).click();
 await arrivedOrder.getByText('Order issue awaiting farmer response: Order not received.').waitFor();
 await arrivedOrder.getByText('Receipt confirmation is paused while this issue is open.',{exact:true}).waitFor();
 assert.equal(await arrivedOrder.getByRole('button',{name:'Confirm receipt',exact:true}).count(),0);
 orders[1].dispute={...orders[1].dispute,status:'responded',resolution:'I can arrange another delivery.',last_activity_at:'2026-11-28T07:00:00Z'};
 await page.clock.fastForward(31_000);
 await arrivedOrder.getByText('Review the farmer’s response and choose how to continue.',{exact:true}).waitFor();
 orders[1].dispute.resolution='I can send a replacement this evening.';
 orders[1].dispute.last_activity_at='2026-11-28T12:00:00Z';
 await arrivedOrder.getByRole('button',{name:'Accept resolution'}).click();
 await page.getByRole('alert').filter({hasText:'The response changed'}).waitFor({timeout:5000});
 await arrivedOrder.getByText('Farmer response: I can send a replacement this evening.').waitFor();
 assert.match(await arrivedOrder.getByText(/Issue updated/).innerText(),/28 Nov 2026, 5:30\s*pm IST/i);
 assert.equal(await arrivedOrder.getByText(/Latest delivery milestone/).locator('time').getAttribute('datetime'),demoTime);
 assert.equal(orders[1].dispute.status,'responded');
 await arrivedOrder.getByRole('button',{name:'Accept resolution'}).click();
 await arrivedOrder.getByText('Order issue resolved: Order not received.').waitFor();
 await arrivedOrder.getByRole('button',{name:'Confirm receipt',exact:true}).waitFor();
 failOrderHistory=true;
 await page.clock.fastForward(31_000);
 const refreshWarning=page.getByText('Could not check for updates. Use Refresh orders to try again.');
 await refreshWarning.waitFor();
 failOrderHistory=false;
 await page.evaluate(()=>window.dispatchEvent(new Event('online')));
 await refreshWarning.waitFor({state:'detached'});
 await page.evaluate(()=>Object.defineProperty(document,'visibilityState',{value:'hidden',configurable:true}));
 const readsWhileHidden=orderHistoryReads;
 await page.clock.fastForward(31_000);
 assert.equal(orderHistoryReads,readsWhileHidden,'A hidden tab should not poll order history');
 orders[1].status='delivered';
 await page.evaluate(()=>{delete document.visibilityState;document.dispatchEvent(new Event('visibilitychange'))});
 await arrivedOrder.getByText('You confirmed receipt.',{exact:true}).waitFor();
 const linking=page.getByRole('heading',{name:'WhatsApp account'}).locator('..');
 // A ticket can render before its status request finishes and the poll is installed.
 const waitForLinkPolling=()=>page.waitForFunction(()=>[...document.querySelectorAll('button')].some(
  button=>button.textContent==='Refresh linking status'&&!button.disabled
 ));
 await linking.getByLabel('WhatsApp phone number (with country code)').fill('919000000001');
 await linking.getByRole('checkbox').check();
 await linking.getByRole('button',{name:'Generate linking code'}).click();
 await linking.getByText('LINK '+linkingCodes[0],{exact:true}).waitFor();
 await waitForLinkPolling();
 waStatus={...waStatus,expires_at:new Date(Date.parse(waStatus.expires_at)+30_000).toISOString()};
 await page.evaluate(()=>window.dispatchEvent(new Event('focus')));
 await linking.getByText('LINK '+linkingCodes[0],{exact:true}).waitFor({state:'detached',timeout:5000});
 await linking.getByRole('button',{name:'Generate linking code'}).click();
 await linking.getByText('LINK '+linkingCodes[1],{exact:true}).waitFor();
 await waitForLinkPolling();
 waStatus={status:'linked',last4:'0001'};
 await page.clock.fastForward(6_000);
 await linking.getByText('Linked · number ending 0001',{exact:true}).waitFor({timeout:5000});
 assert.equal(await linking.locator('code').count(),0);
 await page.setViewportSize({width:390,height:500});
 await page.evaluate(()=>window.scrollTo(0,document.body.scrollHeight));
 await page.waitForFunction(()=>window.scrollY>0);
 await page.getByRole('button',{name:'Sign out',exact:true}).evaluate(el=>el.click());
 await page.getByRole('button',{name:'Get started',exact:true}).waitFor();
 await page.waitForFunction(()=>window.scrollY===0);
 assert.equal(await page.evaluate(()=>document.activeElement?.matches('main.landing-main h1')),true);
 assert.equal(await page.getByRole('heading',{name:"Fresh from our farmers",exact:true}).count(),0,'Private workspace survived sign-out');
 assert.equal(await page.getByRole('heading',{name:'WhatsApp account',exact:true}).count(),0);
 assert.equal(await page.locator('main.dashboard-main').count(),0);
 assert.equal(await page.locator('main.landing-main').count(),1);
 assert.equal(await page.getByRole('button',{name:'Sign out',exact:true}).count(),0);
 await page.getByRole('button',{name:'Get started',exact:true}).click();
 await page.getByRole('button',{name:'Open farmer dashboard',exact:true}).waitFor();
 assert.equal(await page.getByRole('button',{name:'Open FPO dashboard',exact:true}).count(),0);
 assert.equal(await page.getByRole('button',{name:'Open customer dashboard',exact:true}).count(),1);
 assert.deepEqual(errors,[]);assert.deepEqual(unexpected,[]);
 await page.close();console.log('PASS 08J: mobile two-farmer checkout, lost-response recovery after reload and independent cancellation (mocked browser API)');
}finally{await browser?.close();server.kill()}
