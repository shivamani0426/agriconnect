import {chromium} from 'playwright';
import {spawn} from 'node:child_process';
import assert from 'node:assert/strict';
const origin='http://127.0.0.1:4179',host='https://v2-test.supabase.co';
const server=spawn(process.execPath,['node_modules/vite/bin/vite.js','--host','127.0.0.1','--port','4179','--strictPort'],{env:{...process.env,VITE_AGRICONNECT_V2_PREVIEW:'true',VITE_SUPABASE_URL:host,VITE_SUPABASE_PUBLISHABLE_KEY:'sb_publishable_mock_only'},stdio:'ignore'});
const uid='080b0000-0000-4000-8000-000000000001',sid='080b0000-0000-4000-8000-000000000002',lid='080b0000-0000-4000-8000-000000000003';
const user={id:uid,aud:'authenticated',role:'authenticated',email:'test@example.invalid',app_metadata:{provider:'email'},user_metadata:{},created_at:new Date().toISOString()};
const token=[Buffer.from(JSON.stringify({alg:'HS256',typ:'JWT'})).toString('base64url'),Buffer.from(JSON.stringify({sub:uid,role:'authenticated',exp:Math.floor(Date.now()/1000)+3600})).toString('base64url'),'mock-signature'].join('.');
const session={access_token:token,refresh_token:'mock-refresh',token_type:'bearer',expires_in:3600,expires_at:Math.floor(Date.now()/1000)+3600,user};
let inventoryReads=0;
let failInventoryRead=false;
let browser,seller=null,lots=[],attempts=[],uploads=[],photoDrafts=[],legacyCalls=[];
let expireNextPhotoDraft=false;
let accountRole='manager';
let failWorkspaceLoad=true,failOrdersLoad=true;
const orderIssue={category:'not_received',details:'The test delivery did not arrive.',status:'open',resolution:null};
const order={id:'08410000-0000-4000-8000-000000000001',created_at:'2026-11-29T00:00:00Z',status:'arrived',seller_name:'Local Test Farm',address:'Demo address',gross_paise:3000,farmer_paise:3000,platform_paise:0,payment_status:'simulated_paid',lines:[],dispute:orderIssue};
order.events=[{status:'arrived',created_at:'2026-11-29T02:30:00Z'}];
try{
 for(let i=0;i<60;i++){try{if((await fetch(origin)).ok)break}catch{}await new Promise(r=>setTimeout(r,200))}
 browser=await chromium.launch({headless:true});
 const page=await browser.newPage({viewport:{width:390,height:844},reducedMotion:'reduce',timezoneId:'America/Los_Angeles'});
 await page.clock.setFixedTime(new Date('2026-12-12T18:37:00Z'));
 const jpeg=await page.evaluate(()=>document.createElement('canvas').toDataURL('image/jpeg').split(',')[1]);
 const webp=await page.evaluate(()=>document.createElement('canvas').toDataURL('image/webp'));
 assert.match(webp,/^data:image\/webp;base64,/);
 const errors=[];page.on('pageerror',e=>errors.push(e.message));
 await page.addInitScript(s=>localStorage.setItem('sb-v2-test-auth-token',JSON.stringify(s)),session);
 await page.route(host+'/**',async route=>{
  const req=route.request(),p=new URL(req.url()).pathname;
  const send=(body,status=200)=>route.fulfill({status,contentType:'application/json',headers:{'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'GET,POST,OPTIONS'},body:JSON.stringify(body)});
  if(req.method()==='OPTIONS')return send({});
  if(p==='/auth/v1/user')return send(user);
 if(p==='/auth/v1/logout')return route.fulfill({status:204,headers:{'access-control-allow-origin':'*','access-control-allow-headers':'*','access-control-allow-methods':'GET,POST,OPTIONS'}});
  if(p.endsWith('/profiles'))return send({display_name:'Test Farmer',account_role:accountRole});
  if(p.endsWith('/rpc/v2_choose_legacy_role')){
   assert.deepEqual(req.postDataJSON(),{p_role:'farmer'});
   accountRole='farmer';
   return send(accountRole);
  }
  if(p.endsWith('/rpc/v2_order_history')){
   if(failOrdersLoad){failOrdersLoad=false;return send({message:'Network issue'},503)}
   return send([order]);
  }
  if(p.endsWith('/rpc/v2_earnings'))return send({delivered_paise:0,pending_paise:3000,cancelled_paise:0});
  if(p.endsWith('/rpc/v2_respond_order_dispute')){
   assert.deepEqual(req.postDataJSON(),{p_order:order.id,p_response:'I can arrange another delivery.'});
   orderIssue.status='responded';
   orderIssue.resolution='I can arrange another delivery.';
   return send(null);
  }
  if(p.endsWith('/rpc/wa_status'))return send({status:'unlinked'});
  if(p.endsWith('/rpc/v2_my_seller')){
   if(failWorkspaceLoad){failWorkspaceLoad=false;return send({message:'Network issue'},503)}
   return send(seller?[seller]:[]);
  }
  if(p.endsWith('/rpc/v2_my_inventory')){inventoryReads++;return failInventoryRead?send({message:"Inventory connection lost"},503):send(lots)}
  if(p.endsWith('/rpc/v2_register_seller')){seller={id:sid,display_name:req.postDataJSON().p_name};return send(sid)}
  if(p.endsWith('/rpc/v2_begin_web_photo')){
   const {p_request,p_extension}=req.postDataJSON();
   const path=sid+'/'+p_request+'.'+p_extension;
   photoDrafts.push(path);
   if(expireNextPhotoDraft){
    expireNextPhotoDraft=false;
    return send({message:'Photo upload expired',code:'PZ001'},400);
   }
   return send(path);
  }
  if(p.startsWith('/storage/v1/object/v2-produce-photos/')){
   assert.equal(req.method(),'POST');
   assert.equal(req.headers()['x-upsert'],'false');
   assert.ok(req.postDataBuffer().includes(Buffer.from('Content-Type: image/jpeg')));
   assert.ok(req.postDataBuffer().includes(Buffer.from([255,216,255])));
   const path=p.slice('/storage/v1/object/v2-produce-photos/'.length);
   uploads.push(path);
   return send({Key:'v2-produce-photos/'+path});
  }
  if(p.startsWith('/storage/v1/object/sign/v2-produce-photos/')){
   assert.equal(p,'/storage/v1/object/sign/v2-produce-photos/'+uploads[0]);
   if(req.method()==='POST')return send({signedURL:p.slice('/storage/v1'.length)+'?token=farmer-photo'});
   return route.fulfill({status:200,contentType:'image/jpeg',body:Buffer.from(jpeg,'base64')});
  }
  if(p.endsWith('/rpc/v2_publish_lot')){
   const b=req.postDataJSON();
   if(b.p_crop==='Rejected crop')return send({code:'P0001',message:'Invalid produce details'},400);
   attempts.push(b);
   if(!lots.length)lots=[{lot_id:lid,crop:b.p_crop,grade:b.p_grade,harvest_date:b.p_date,price_paise_per_kg:b.p_price,total_kg:b.p_quantity,available_kg:b.p_quantity,reserved_kg:0,delivered_kg:0,published:true,photo_path:b.p_photo}];
   assert.deepEqual(b,attempts[0]);
   if(attempts.length<=2)return route.abort('failed');
   failInventoryRead=true;
   return send(lid);
  }
  if(p.endsWith('/rpc/v2_save_listing')){
   const b=req.postDataJSON();assert.equal(b.p_id,lid);
   if(b.p_old_price!==lots[0].price_paise_per_kg||b.p_old_published!==lots[0].published)return send(false);
   lots[0].price_paise_per_kg=b.p_price;lots[0].published=b.p_published;failInventoryRead=true;return send(true);
  }
  legacyCalls.push(p);return send([]);
 });
 await page.goto(origin);
 await page.getByRole('heading',{name:'Choose your AgriConnect dashboard'}).waitFor();
 assert.equal(await page.getByText('FPO manager dashboard',{exact:true}).count(),0);
 await page.getByLabel('Marketplace role').selectOption('farmer');
 await page.getByLabel('I understand this is a one-time choice.').check();
 await page.getByRole('button',{name:'Open dashboard',exact:true}).click();
 await page.getByRole('heading',{name:'My farm',exact:true}).waitFor();
 await page.getByText('Could not load your farm workspace. Try again.',{exact:true}).waitFor();
 assert.equal(await page.getByRole('button',{name:'Create seller profile'}).count(),0);
 await page.getByRole('button',{name:'Retry farm workspace'}).click();
 await page.getByLabel('Farmer name shown to customers').fill('Local Test Farm');
 await page.getByRole('button',{name:'Create seller profile'}).click();
 await page.getByRole('heading',{name:'Publish a harvest'}).waitFor();
 const harvestDate=page.getByLabel('Harvest date');
 assert.equal(await harvestDate.inputValue(),'2026-12-13');
 assert.equal(await harvestDate.getAttribute('max'),'2026-12-13');
 for(const width of [320,390,768,1280]){await page.setViewportSize({width,height:844});assert.ok(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth+1),'Overflow '+width)}
 await page.getByLabel('Crop name').fill('Tomatoes');
 await page.getByLabel('Quantity (kg)').fill('10');
 await page.getByLabel('Price (₹/kg)').fill('30');
 await page.getByLabel('I own this produce and confirm these details are accurate.').check();
 await page.getByLabel('Crop name').fill('Rejected crop');
 await page.getByRole('button',{name:'Publish directly'}).click();
 await page.getByRole('alert').filter({hasText:'The produce details were rejected'}).waitFor({timeout:5000});
 assert.equal(await page.evaluate(key=>sessionStorage.getItem(key),'agriconnect:publication:'+uid),null);
 await page.getByLabel('Crop name').fill('Tomatoes');
 const photoInput=page.getByLabel('Actual produce photo (optional)');
 const file={name:'tomatoes.png',mimeType:'image/png'};
 await photoInput.setInputFiles({...file,buffer:Buffer.from('not a PNG')});
 await page.getByRole('button',{name:'Publish directly'}).click();
 await page.getByRole('alert').filter({hasText:'This file does not match its image type'}).waitFor();
 await photoInput.setInputFiles({...file,buffer:Buffer.from([137,80,78,71,13,10,26,10])});
 await page.getByRole('button',{name:'Publish directly'}).click();
 await page.getByRole('alert').filter({hasText:'This photo could not be opened'}).waitFor();
 assert.deepEqual(uploads,[]);
 assert.deepEqual(attempts,[]);
 assert.deepEqual(photoDrafts,[]);
 await photoInput.setInputFiles({name:'tomatoes.webp',mimeType:'image/webp',buffer:Buffer.from(webp.split(',')[1],'base64')});
 expireNextPhotoDraft=true;
 await page.getByRole('button',{name:'Publish directly'}).click();
 await page.getByRole('alert').filter({hasText:'The photo upload expired'}).waitFor();
 assert.deepEqual(uploads,[]);
 await page.getByRole('button',{name:'Publish directly'}).click();
 await page.getByRole('alert').filter({hasText:'Failed to fetch'}).waitFor();
 await page.getByRole('button',{name:'Publish directly'}).click();
 await page.getByRole('alert').filter({hasText:'Failed to fetch'}).waitFor();
 const storageKey='agriconnect:publication:'+uid;
 const saved=await page.evaluate(key=>JSON.parse(sessionStorage.getItem(key)),storageKey);
 assert.deepEqual(saved,{sellerId:sid,details:attempts[0]});

 await page.reload();
 await page.getByText('A publication request is still pending for Tomatoes (10 kg).').waitFor();
 assert.equal(attempts.length,2,'Reloading should not submit the request automatically');
 await page.getByRole('button',{name:'Resume publication'}).click();
 await page.getByRole('heading',{name:'My inventory',exact:true}).waitFor();
 assert.equal(attempts.length,3);
 assert.deepEqual(attempts,[saved.details,saved.details,saved.details]);
 assert.deepEqual(uploads,[sid+'/'+attempts[0].p_request+'.jpg']);
 assert.notEqual(photoDrafts[0],uploads[0]);
 assert.deepEqual(photoDrafts.slice(1),[uploads[0],uploads[0],uploads[0]]);
 assert.equal(await page.evaluate(key=>sessionStorage.getItem(key),storageKey),null);
 assert.equal(attempts[0].p_photo,uploads[0]);
 assert.equal(attempts[1].p_photo,uploads[0]);
 const inventory=page.locator('section').filter({has:page.getByRole('heading',{name:'My inventory',exact:true})}).last();
 await page.getByText('Produce published directly to the marketplace.',{exact:true}).waitFor();
 await inventory.getByText('Could not check for inventory updates. Use Refresh to try again.').waitFor({timeout:5000});
 assert.equal(await page.getByRole('alert').count(),0,'A confirmed publication must not show an inventory load error');
 failInventoryRead=false;
 await page.getByRole('button',{name:'Refresh',exact:true}).click();
 const inventoryPhoto=inventory.getByRole('img',{name:'Tomatoes produce photo'});
 await inventoryPhoto.scrollIntoViewIfNeeded();
 await page.waitForFunction(()=>document.querySelector('img[alt="Tomatoes produce photo"]')?.naturalWidth>0);
 // WhatsApp hides the crop and changes the price while the web form is open.
 await inventory.getByLabel('Price (₹/kg)').fill('31');
 Object.assign(lots[0],{price_paise_per_kg:3350,published:false});
 const readsBeforeFocus=inventoryReads;
 await inventory.getByLabel('Price (₹/kg)').blur();
 await page.evaluate(()=>window.dispatchEvent(new Event('focus')));
 assert.equal(await inventory.getByLabel('Price (₹/kg)').inputValue(),'31');
 assert.equal(inventoryReads,readsBeforeFocus,'Do not refresh over a draft after the farmer leaves the price field');
 await inventory.getByRole('button',{name:'Save listing'}).click();
 await page.getByText(/This listing changed elsewhere/).waitFor({timeout:5000});
 assert.equal(await inventory.getByLabel('Price (₹/kg)').inputValue(),'33.5');
 assert.equal(await inventory.getByLabel('Visible in marketplace').isChecked(),false);
 await inventory.getByLabel('Price (₹/kg)').fill('32');
 await inventory.getByLabel('Visible in marketplace').uncheck();
 await inventory.getByRole('button',{name:'Save listing'}).click();
 await page.getByText('Listing updated.',{exact:true}).waitFor();
 await inventory.getByText('Could not check for inventory updates. Use Refresh to try again.').waitFor({timeout:5000});
 assert.equal(await page.getByRole('alert').count(),0,'A confirmed save must not show an inventory load error');
 assert.equal(await inventory.getByLabel('Price (₹/kg)').inputValue(),'32');
 failInventoryRead=false;
 assert.equal(lots[0].price_paise_per_kg,3200);assert.equal(lots[0].published,false);
 assert.equal(await inventoryPhoto.isVisible(),true);
 Object.assign(lots[0],{price_paise_per_kg:3950,published:true,available_kg:3.25});
 await page.evaluate(()=>{document.activeElement.blur();window.dispatchEvent(new Event('focus'))});
 await inventory.getByText(/3.25 kg available/).waitFor({timeout:5000});
 assert.equal(await inventory.getByLabel('Price (₹/kg)').inputValue(),'39.5');
 assert.equal(await inventory.getByLabel('Visible in marketplace').isChecked(),true);
 const farmerNav=page.getByRole('group',{name:'Farmer dashboard sections'});
 assert.equal(await farmerNav.getByRole('button',{name:'My inventory',pressed:true}).count(),1);
 await farmerNav.getByRole('button',{name:'Customer orders',pressed:false}).press('Space');
 await farmerNav.getByRole('button',{name:'Customer orders',pressed:true}).waitFor();
 await page.getByText('Could not load your orders. Try again.',{exact:true}).waitFor();
 assert.equal(await page.getByText('No orders yet.',{exact:true}).count(),0);
 await page.getByRole('button',{name:'Refresh orders'}).click();
 await page.getByText(orderIssue.details,{exact:true}).waitFor();
 await page.getByText('Respond to the reported issue below.',{exact:true}).waitFor();
 const currentStage=page.getByRole('list',{name:'Order timeline'}).locator('[aria-current="step"]');
 assert.match(await currentStage.innerText(),/Arrived/);
 assert.equal(await currentStage.locator('time').getAttribute('datetime'),order.events[0].created_at);
 await page.getByLabel('Response to customer').fill('I can arrange another delivery.');
 await page.getByRole('button',{name:'Send proposed resolution'}).click();
 await page.getByText('Order issue awaiting customer decision: Order not received.').waitFor();
 await page.getByText('Waiting for the customer to review your response.',{exact:true}).waitFor();
 await page.setViewportSize({width:390,height:500});
 await page.evaluate(()=>window.scrollTo(0,document.body.scrollHeight));
 await page.waitForFunction(()=>window.scrollY>0);
 await page.getByRole('button',{name:'Sign out',exact:true}).evaluate(el=>el.click());
 await page.getByRole('button',{name:'Get started',exact:true}).waitFor();
 await page.waitForFunction(()=>window.scrollY===0);
 assert.equal(await page.evaluate(()=>document.activeElement?.matches('main.landing-main h1')),true);
 assert.equal(await page.getByRole('heading',{name:"My farm",exact:true}).count(),0,'Private workspace survived sign-out');
 assert.equal(await page.getByRole('heading',{name:'WhatsApp account',exact:true}).count(),0);
 assert.equal(await page.locator('main.dashboard-main').count(),0);
 assert.equal(await page.locator('main.landing-main').count(),1);
 assert.equal(await page.getByRole('button',{name:'Sign out',exact:true}).count(),0);
 await page.getByRole('button',{name:'Get started',exact:true}).click();
 await page.getByRole('button',{name:'Open farmer dashboard',exact:true}).waitFor();
 assert.equal(await page.getByRole('button',{name:'Open FPO dashboard',exact:true}).count(),0);
 assert.equal(await page.getByRole('button',{name:'Open customer dashboard',exact:true}).count(),1);
 assert.deepEqual(legacyCalls,[]);assert.deepEqual(errors,[]);
 await page.close();
 console.log('PASS: seller registration, listing retry after reload, inventory, farmer response to an order issue, and clean sign-out');
}finally{await browser?.close();server.kill()}
