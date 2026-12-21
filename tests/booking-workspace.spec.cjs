// Local UI regression test. Supabase is mocked; no live data is written.
// Run: node tests/booking-workspace.spec.cjs (Playwright + Chromium installed).
const assert = require('node:assert/strict');
const http = require('node:http');
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');
const root=path.resolve(__dirname,'../preview');
const fixture = `<!doctype html><html lang="ar" dir="rtl"><meta name="viewport" content="width=device-width, initial-scale=1"><link rel="stylesheet" href="/theme.css"><body><div id="scheduleActions"></div><div id="agenda"></div><form id="offerForm" hidden><select name="service" required></select><input name="start" type="datetime-local" required><button>نشر الموعد</button></form><div id="marketingPreferences" hidden><input id="marketingOptIn" type="checkbox"><p id="marketingPrefStatus"></p></div><div id="marketingAlert" hidden></div><div id="discoverActions"></div><div id="directory"></div><script type="module">
import {openWorkspace} from '/role-workspace.js';
window.toast = message => {window.lastToast=message};
window.confirm = message => {window.lastConfirm=message;return true};
window.calls=[];
window.mode=new URLSearchParams(location.search).get('role')||'customer';
window.active=false;window.failAgenda=false;window.failServices=window.mode==='barber';
const slots=[
{id:'late',starts_at:new Date(Date.now()+3*3600000).toISOString(),shop:'صالون بيروت',branch:'الفرع الرئيسي',city:'إسطنبول',service:'حلاقة شعر',barber:'أحمد',price:450,currency:'TRY'},
{id:'early',starts_at:new Date(Date.now()+30*60000).toISOString(),shop:'صالون الشام',branch:'الفرع الرئيسي',city:'دمشق',service:'حلاقة لحية',barber:'علي',price:250,currency:'TRY',regular_price:500,offer_id:'offer',offer_kind:'first_visit',offer_percent:50}
];
const db={rpc:async(name,args)=>{
 window.calls.push({name,args});
 if(name==='mobile_agenda')return window.failAgenda?{error:{message:'test_error'}}:{data:window.active?[{id:'appt',starts_at:slots[1].starts_at,service:slots[1].service,counterpart:'علي',branch:'الفرع الرئيسي',status:'confirmed'}]:[]};
 if(name==='marketing_preference')return {data:args.enabled??false};
 if(name==='customer_offer_slots')return {data:slots};
 if(name==='mobile_book_with_offer'){window.active=true;return {data:null};}
 if(name==='mobile_cancel'){window.active=false;return {data:null};}
 if(name==='mobile_barber_services')return window.failServices?{error:{message:'offline'}}:{data:[{id:'s1',label:'حلاقة شعر'}]};
 if(name==='mobile_offer')return {data:null};
 return {error:{message:'unexpected_rpc'}};
}};
await openWorkspace(db,window.mode,section=>window.currentPage=section);
window.ready=true;
</script></body></html>`;
const server=http.createServer((req,res)=>{
 const url=new URL(req.url,'http://localhost');
 if(url.pathname==='/'){res.setHeader('Content-Type','text/html; charset=utf-8');return res.end(fixture)}
 const file=path.join(root,url.pathname.slice(1));
 if(!file.startsWith(root+path.sep)||!fs.existsSync(file)){res.statusCode=404;return res.end()}
 res.setHeader('Content-Type',file.endsWith('.js')?'application/javascript; charset=utf-8':'text/css; charset=utf-8');res.end(fs.readFileSync(file));
});
(async()=>{
 await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
 const browser=await chromium.launch({...(process.env.CHROMIUM_PATH?{executablePath:process.env.CHROMIUM_PATH}:{}),args:['--no-sandbox']});
 const page=await browser.newPage({viewport:{width:390,height:844}});
 const errors=[];page.on('pageerror',e=>errors.push(e.message));
 const url='http://127.0.0.1:'+server.address().port;
 try{
  await page.goto(url);await page.waitForFunction(()=>window.ready);
  assert.match(await page.locator('#directory article').first().innerText(),/صالون الشام/);
  assert.equal(await page.locator('#directory article').count(),2);
  assert.match(await page.locator('#directory article').first().innerText(),/خصم 50%/);
  await page.getByLabel('العروض',{exact:true}).selectOption('offers');
  assert.equal(await page.locator('#directory article').count(),1);
  await page.getByLabel('العروض',{exact:true}).selectOption('');
  await page.locator('#marketingOptIn').check();
  await page.locator('#marketingAlert').waitFor({state:'visible'});
  await page.getByLabel('المدينة',{exact:true}).selectOption('إسطنبول');
  assert.equal(await page.locator('#directory article').count(),1);
  await page.getByLabel('المدينة',{exact:true}).selectOption('');
  await page.getByLabel('البحث في المواعيد').fill('علي');
  assert.equal(await page.locator('#directory article').count(),1);
  await page.getByLabel('البحث في المواعيد').fill('');
  await page.getByLabel('الخدمة',{exact:true}).selectOption('حلاقة لحية');
  assert.equal(await page.locator('#directory article').count(),1);
  await page.getByLabel('الخدمة',{exact:true}).selectOption('');
  await page.getByRole('button',{name:'حجز الموعد'}).first().click();
  await page.waitForFunction(()=>window.active && document.querySelectorAll('.slot-book:disabled').length===2);
  assert.equal(await page.evaluate(()=>window.calls.filter(x=>x.name==='mobile_book_with_offer').length),1);
  assert.deepEqual(await page.evaluate(()=>window.calls.find(x=>x.name==='mobile_book_with_offer').args),{slot:'early',expected_price:250,offer:'offer'});
  assert.equal(await page.evaluate(()=>window.currentPage),'schedule');
  await page.getByRole('button',{name:'إلغاء الموعد'}).click();
  await page.waitForFunction(()=>!window.active && document.querySelectorAll('.slot-book:not(:disabled)').length===2);
  assert.equal(await page.evaluate(()=>window.calls.find(x=>x.name==='mobile_cancel').args.acknowledge_late),true);
  await page.evaluate(()=>window.failAgenda=true);
  await page.getByRole('button',{name:'تحديث الأوقات'}).click();
  await page.waitForFunction(()=>document.querySelectorAll('.slot-book:disabled').length===2);
  await page.evaluate(()=>window.failAgenda=false);
  await page.getByRole('button',{name:'تحديث الأوقات'}).click();
  await page.waitForFunction(()=>document.querySelectorAll('.slot-book:not(:disabled)').length===2);
  assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);
  console.log('PASS: chronological order, city/service/text filters, booking lock, late cancellation, refresh/recovery, mobile layout');
  await page.goto(url+'/?role=barber');await page.waitForFunction(()=>window.ready);
  assert.equal(await page.getByRole('button',{name:'نشر الموعد'}).isDisabled(),true);
  await page.evaluate(()=>window.failServices=false);
  await page.getByRole('button',{name:'تحديث الخدمات'}).click();
  await page.waitForFunction(()=>!document.querySelector('#offerForm button').disabled);
  await page.locator('select[name=service]').selectOption('s1');
  const local=await page.evaluate(()=>{const d=new Date(Date.now()+60*60000);return new Date(d.getTime()-d.getTimezoneOffset()*60000).toISOString().slice(0,16)});
  await page.locator('input[name=start]').fill(local);
  await page.getByRole('button',{name:'نشر الموعد'}).click();
  await page.waitForFunction(()=>window.calls.some(x=>x.name==='mobile_offer'));
  assert.equal(await page.evaluate(()=>window.calls.find(x=>x.name==='mobile_offer').args.service),'s1');
  assert.deepEqual(errors,[]);
  console.log('PASS: barber service retry, publishing valid slot, no browser JS errors');
 }finally{await browser.close();server.close();}
})().catch(e=>{console.error(e);server.close();process.exitCode=1});
