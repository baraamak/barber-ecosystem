import assert from 'node:assert/strict';
import {openWorkspace} from '../preview/role-workspace.js';

class Element {
  constructor(tag='div',label=''){this.tagName=tag.toUpperCase();this.children=[];this.value='';this.disabled=false;this.attrs={};this.textContent=label}
  set textContent(value){this.label=value;this.children=[]}
  get textContent(){return this.label+this.children.map(c=>c.textContent).join(' ')}
  append(...items){this.children.push(...items)}
  replaceChildren(...items){this.label='';this.children=items;if(this.tagName==='SELECT')this.value=items[0]?.value||''}
  setAttribute(k,v){this.attrs[k]=v}
  get options(){return this.children}
  querySelector(tag){return this.children.find(x=>x.tagName===tag.toUpperCase())}
  addEventListener(){}
  reset(){for(const el of Object.values(this.elements||{}))el.value=''}
}
const fixtures=()=>{
 const els=Object.fromEntries(['agenda','directory','discoverActions','scheduleActions','offerForm'].map(k=>[k,new Element()]));
 const form=els.offerForm;form.elements={service:new Element('select'),start:new Element('input')};form.append(new Element('button'));
 globalThis.document={querySelector:s=>els[s.slice(1)],createElement:s=>new Element(s)};
 globalThis.Option=class extends Element{constructor(label,value){super('option',label);this.value=value}};
 globalThis.toast=()=>{};globalThis.confirm=()=>true;return els;
};
const slots=[
{id:'late',starts_at:new Date(Date.now()+3*3600000).toISOString(),shop:'Salon B',branch:'B',city:'Istanbul',service:'Hair',barber:'Ahmad',price:450,currency:'TRY'},
{id:'early',starts_at:new Date(Date.now()+30*60000).toISOString(),shop:'Salon A',branch:'A',city:'Damascus',service:'Beard',barber:'Ali',price:250,currency:'TRY',regular_price:500,offer_id:'discount',offer_kind:'first_visit',offer_percent:50}
];
let active=false, failAgenda=false, failServices=true;
const calls=[];
const db={rpc:async(name,args)=>{
 calls.push({name,args});
 if(name==='mobile_agenda')return failAgenda?{error:{message:'offline'}}:{data:active?[{id:'appt',starts_at:slots[1].starts_at,service:'Beard',counterpart:'Ali',branch:'A',status:'confirmed'}]:[]};
 if(name==='customer_offer_slots')return {data:slots};
 if(name==='mobile_book_with_offer'){active=true;return {data:null}}
 if(name==='mobile_cancel'){active=false;return {data:null}}
 if(name==='mobile_barber_services')return failServices?{error:{message:'offline'}}:{data:[{id:'service',label:'Hair'}]};
 if(name==='mobile_offer')return {data:null};
 throw Error('unexpected RPC '+name);
}};
let els=fixtures();let destination;
await openWorkspace(db,'customer',section=>destination=section);
const cards=()=>els.directory.children.filter(x=>x.tagName==='ARTICLE');
const books=()=>cards().map(x=>x.querySelector('button'));
assert.match(cards()[0].textContent,/Salon A/);
const [search,city,service]=els.discoverActions.children[0].children;
city.value='Istanbul';city.onchange();assert.equal(cards().length,1);assert.match(cards()[0].textContent,/Salon B/);
city.value='';city.onchange();search.value='Ali';search.oninput();assert.equal(cards().length,1);
search.value='';search.oninput();service.value='Hair';service.onchange();assert.equal(cards().length,1);
service.value='';service.onchange();assert.equal(cards().length,2);
await books()[0].onclick();assert.equal(destination,'schedule');assert.ok(books().every(b=>b.disabled));
assert.equal(calls.filter(c=>c.name==='mobile_book_with_offer').length,1);assert.deepEqual(calls.find(x=>x.name==='mobile_book_with_offer').args,{slot:'early',expected_price:250,offer:'discount'});
await els.agenda.children[0].querySelector('button').onclick();
assert.equal(calls.find(c=>c.name==='mobile_cancel').args.acknowledge_late,true);assert.ok(books().every(b=>!b.disabled));
const refresh=els.discoverActions.children.find(x=>x.textContent==='تحديث الأوقات');
failAgenda=true;await refresh.onclick();assert.ok(books().every(b=>b.disabled));
failAgenda=false;await refresh.onclick();assert.ok(books().every(b=>!b.disabled));
console.log('PASS: sorting, search, city/service filtering, one active booking, late cancellation and fail-closed retry');
els=fixtures();await openWorkspace(db,'barber',()=>{});
const form=els.offerForm;assert.equal(form.querySelector('button').disabled,true);
failServices=false;await els.scheduleActions.children.find(x=>x.textContent==='تحديث الخدمات').onclick();
assert.equal(form.querySelector('button').disabled,false);
form.elements.service.value='service';form.elements.start.value=new Date(Date.now()+3600000).toISOString();
await form.onsubmit({preventDefault(){}});
assert.equal(calls.find(x=>x.name==='mobile_offer').args.service,'service');
console.log('PASS: barber retry and valid slot submission');

