import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
import {randomUUID,randomBytes} from 'node:crypto';
import assert from 'node:assert/strict';

if(process.env.AGRICONNECT_DISPOSABLE_CI!=='1'||
   process.env.PGDATABASE!=='agricitest_restored'||
   !['localhost','127.0.0.1'].includes(process.env.PGHOST)){
 throw Error('This test requires the disposable, restored CI database');
}
const exec=promisify(execFile);
async function run(sql){
 const {stdout}=await exec('psql',['-X','-qAt','-v','ON_ERROR_STOP=1','-c',sql],{timeout:30000});
 return stdout.trim().split('\n').at(-1);
}
assert.equal(await run('select current_database()'),'agricitest_restored');
assert.equal(await run('select count(*) from private.v2_legacy_archive'),'1');

const farmers=Array.from({length:2},()=>randomUUID());
const customers=Array.from({length:8},(_,i)=>({
 id:randomUUID(),request:randomUUID(),phone:i<4?'91900006310'+i:null
}));
const people=[
 ...farmers.map(id=>({id,role:'farmer'})),
 ...customers.map(({id})=>({id,role:'customer'}))
];
const address='Demo race address';
const web=(uid,sql,gate='')=>run(`
 set role authenticated;
 select set_config('request.jwt.claim.sub','${uid}',false);
 ${gate}
 ${sql}
`);
const hash=()=>randomBytes(32).toString('hex');
const prepare=(phone,route,command,id,gate='')=>run(`
 set role service_role;
 ${gate}
 select public.v2_wa_prepare('${id}','${phone}','${route}','${command}');
`);
const reply=async id=>JSON.parse(await run(`
 select reply from private.wa_relay_outbox where message_hash='${id}'
`));

await run(`
 insert into auth.users(id,email) values ${people.map(({id})=>`('${id}','${id}@example.invalid')`).join(',')};
 insert into public.profiles(id,display_name,account_role) values
  ${people.map(({id,role})=>`('${id}','Checkout race fixture','${role}')`).join(',')};
 insert into private.wa_links(user_id,phone) values
  ${customers.filter(c=>c.phone).map(c=>`('${c.id}','${c.phone}')`).join(',')};
`);
const lots=await Promise.all(farmers.map((id,i)=>web(id,`
 select public.v2_register_seller('Checkout Race Farm ${i}');
 select public.v2_publish_lot('Race produce ${i}','A',current_date,3000,6,gen_random_uuid());
`)));

async function choose(phone,action){
 const id=hash();
 const code=await run(`
  select 'ac_menu:'||s.token||':'||actions.slot
  from private.wa_links w join private.v2_wa_state s on s.user_id=w.user_id
  cross join lateral jsonb_array_elements(s.actions) with ordinality actions(a,slot)
  where w.phone='${phone}' and actions.a->>'act'='${action}';
 `);
 assert.match(code,/^ac_menu:[0-9a-f-]{36}:[1-7]$/);
 assert.equal(await prepare(phone,'list',code,id),'t');
}

await Promise.all(customers.map(async(c,i)=>{
 const [first,second]=i%2?lots.toReversed():lots;
 await web(c.id,`
  select public.v2_cart_set('${first}',2,3000,0);
  select public.v2_cart_set('${second}',2,3000,1);
 `);
 if(!c.phone)return;
 assert.equal(await prepare(c.phone,'guide','HI',hash()),'t');
 await choose(c.phone,'cart');
 await choose(c.phone,'address');
 const id=hash();
 assert.equal(await prepare(c.phone,'guide',address,id),'t');
 c.tap=(await reply(id)).buttons[0].id;
 assert.match(c.tap,/^ac_confirm:[0-9a-f-]{36}$/);
 c.message=hash();
}));

const gateTime=await run("select (clock_timestamp()+interval '2 seconds')::text");
const gate=`select pg_sleep_until('${gateTime}'::timestamptz);`;
const checkout=c=>`select public.v2_checkout('${c.request}',2,'${address}');`;
const outcomes=await Promise.all(customers.map(async c=>{
 if(c.phone){
  assert.equal(await prepare(c.phone,'button',c.tap,c.message,gate),'t');
  return null;
 }
 try{return await web(c.id,checkout(c),gate);}
 catch(error){
  if(!error.stderr?.includes('Stock or price changed; refresh'))throw error;
  return null;
 }
}));

const customerIds=customers.map(c=>`'${c.id}'`).join(',');
const winners=JSON.parse(await run(`
 select json_agg(json_build_object('id',c.id,'customer',c.customer_id,'orders',(
  select count(*) from private.v2_orders o where o.checkout_id=c.id)))
 from private.v2_checkouts c where c.customer_id in (${customerIds})
`));
assert.equal(winners.length,3);
assert.ok(winners.every(w=>w.orders===2),'A winning checkout must create both seller orders');
for(const [i,c] of customers.entries()){
 const winner=winners.find(w=>w.customer===c.id);
 const cart=JSON.parse(await web(c.id,'select public.v2_cart()'));
 assert.equal(cart.lines.length,winner?0:2,'A rejected checkout must keep both cart lines');
 if(c.phone){
  const delivered=await reply(c.message);
  assert.match(delivered.body,winner?/Demo order placed.*₹120\.00/s:/Stock, price or order changed/);
  if(winner){
   const references=JSON.parse(await run(`select json_agg('#'||left(id::text,8)) from private.v2_orders where checkout_id='${winner.id}'`));
   assert.ok(references.every(reference=>delivered.body.includes(reference)));
  }
  assert.equal(await prepare(c.phone,'button',c.tap,c.message),'f');
 }else{
  assert.equal(outcomes[i],winner?.id??null);
  if(winner)assert.equal(await web(c.id,checkout(c)),winner.id);
 }
}
assert.equal(await run(`
 select count(*) from private.v2_lots
 where id in ('${lots[0]}','${lots[1]}') and available_kg=0 and reserved_kg=6 and delivered_kg=0
`),'2');

const order=await run(`select id from private.v2_orders where checkout_id='${winners[0].id}' order by id limit 1`);
await web(winners[0].customer,`select public.v2_transition('${order}','cancelled'); select public.v2_transition('${order}','cancelled');`);
assert.equal(await run(`
 select count(*) from private.v2_lots
 where id in ('${lots[0]}','${lots[1]}') and available_kg=2 and reserved_kg=4
`),'1','Cancelling one seller order should restore exactly one allocation');
assert.equal(await run(`select count(*) from private.v2_checkouts where customer_id in (${customerIds})`),'3');
console.log('PASS: two-farmer web and WhatsApp checkout race, atomic rejection, retry deduplication and exact stock restoration');
