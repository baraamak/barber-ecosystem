// Money-like discounts; the server is authoritative for all receipt and wallet operations.
const el=(tag,text,cls)=>{const d=document.createElement(tag);if(text!==undefined)d.textContent=text;if(cls)d.className=cls;return d};
export const money=(n,c)=>{try{return new Intl.NumberFormat('ar',{style:'currency',currency:c,currencyDisplay:'name',maximumFractionDigits:2}).format(Number(n))}catch{return Number(n).toFixed(2)+' '+c}};
const date=v=>new Date(v).toLocaleDateString('ar',{dateStyle:'medium'});
const messages={forbidden:'لا تملك صلاحية تنفيذ العملية.',checkout_too_early:'لا يمكن إتمام الحلاقة قبل بدء الموعد.',checkout_quote_changed:'تغيرت قيمة الخصم. أعد فتح الفاتورة قبل تأكيد الدفع.',booking_unavailable:'الحجز لم يعد متاحاً أو تم إتمامه.',missing_booking_price:'لا يوجد سعر محفوظ لهذه الخدمة.',invalid_reward_settings:'تحقق من قيم البرنامج.',invalid_gift_service:'اختر خدمة فعّالة من المحل وبنفس العملة.',invalid_paid_extras:'تحقق من الخدمات الإضافية وأسعارها.',gift_not_eligible:'لم تعد هدية الخدمة مؤهلة للاستخدام.'};
const message=e=>messages[e?.message]||'تعذر الاتصال أو حفظ العملية. أعد المحاولة.';
const say=t=>{if(typeof toast==='function')toast(t)};
async function rpc(db,name,args){const {data,error}=await db.rpc(name,args);if(error)throw error;return data}
function button(label,cb,cls){const b=el('button',label,cls);b.type='button';b.onclick=cb;return b}
const giftLabel=g=>g.gift_kind==='service'?'خدمة '+g.service_name+' مجاناً':money(g.remaining,g.currency);
const condition=(g,c=g.currency)=>'فاتورة خدمات مدفوعة أعلى من '+money(g.required_gross??g.min_invoice??800,c)+' (قبل الخصم، ودون قيمة الخدمة المجانية).';
export async function completeVisit(db,id,onDone=()=>{}){
 let q;const selected=new Set();let useService=false,busy=false,seq=0,closed=false;
 const quote=()=>rpc(db,'checkout_quote_v2',{booking:id,extras:[...selected],redeem_service:useService});
 try{q=await quote()}catch(e){say(message(e));return false}
 if(!q||!Number.isFinite(Number(q.due))){say('لم يتم تحميل الفاتورة.');return false}
 const modal=el('dialog',undefined,'reward-dialog checkout-dialog');modal.setAttribute('aria-labelledby','checkoutTitle');
 const title=el('h2','إتمام الحلاقة');title.id='checkoutTitle';
 const shop=el('p',q.shop,'muted'),extraBox=el('div',undefined,'checkout-extras'),lines=el('div',undefined,'receipt-lines'),giftBox=el('div',undefined,'checkout-gift');
 const feedback=el('p','','checkout-feedback');feedback.setAttribute('aria-live','polite');
 const note=el('p',q.walkin?'بعد استلام المبلغ، أرسل الفاتورة للزبون. تنتظر الزيارة تأكيده قبل منح الهدية.':q.customer_booked?'أكد الدفع بعد تقديم الخدمات الفعلية فقط.':'الحجز غير صادر من حساب الزبون، لذلك لا يمنح هدية.','muted');
 const close=()=>{if(!busy){closed=true;modal.close();modal.remove()}};
 const cancel=button('رجوع',close);
 const done=button(q.walkin?'تأكيد استلام المبلغ وإرسال الفاتورة للزبون':'تأكيد استلام المبلغ وإتمام الحلاقة',async()=>{
  if(busy||closed||done.disabled)return;busy=true;setDisabled(true);cancel.disabled=true;feedback.textContent='جارٍ حفظ الفاتورة…';
  try{const res=await rpc(db,'checkout_complete_v2',{booking:id,extras:[...selected],redeem_service:useService,expected_due:Number(q.due),expected_discount:Number(q.discount),expected_gift:q.gift_id??null,expected_gift_value:Number(q.gift_value||0)});
   closed=true;modal.close();modal.remove();say(res?.awaiting_customer?'تم إرسال الفاتورة. بانتظار تأكيد الزبون.':Number(res?.reward)>0?'تم منح الزبون '+(res.reward_kind==='service'?'خدمة '+res.reward_service+' مجاناً':money(res.reward,res.currency)):'تم حفظ الفاتورة وإتمام الحلاقة');try{await onDone(res)}catch{say('تمت الحلاقة، حدّث القائمة.')}
  }catch(e){feedback.textContent=message(e);busy=false;cancel.disabled=false;await updateQuote();}
 },'primary');
 function setDisabled(v){done.disabled=v;for(const x of modal.querySelectorAll('input'))x.disabled=v;}
 function row(label,val,cls){const x=el('div',undefined,cls);x.append(el('span',label),el('strong',val));lines.append(x);}
 function render(){
  extraBox.replaceChildren();const opts=q.extra_options||[];
  if(opts.length){extraBox.append(el('h3','خدمات إضافية مدفوعة'),el('p','أضف فقط الخدمات التي طلبها الزبون وتم تقديمها.','muted'));
   for(const o of opts){const label=el('label',undefined,'checkout-extra');const input=el('input');input.type='checkbox';input.checked=selected.has(o.id);input.setAttribute('aria-label',o.name+' — '+money(o.price,q.currency));input.onchange=()=>{if(input.checked)selected.add(o.id);else selected.delete(o.id);useService=false;void updateQuote()};label.append(input,el('span',o.name),el('strong',money(o.price,q.currency)));extraBox.append(label)}
  }
  lines.replaceChildren();if(Number(q.promotion_discount)>0){row('سعر الخدمة قبل العرض',money(q.regular_base,q.currency));row('خصم العرض المثبّت عند الحجز','− '+money(q.promotion_discount,q.currency),'reward-discount');}row('سعر الخدمة المحجوزة',money(q.base??q.gross,q.currency));for(const e of q.extras||[])row(e.name,money(e.price,q.currency));row('إجمالي الخدمات المدفوعة',money(q.gross,q.currency),'receipt-subtotal');
  if(q.complimentary_service)row('هدية: '+q.complimentary_service.name,'مجاناً','reward-discount');
  if(Number(q.discount)>0)row('خصم من الهدية السابقة','− '+money(q.discount,q.currency),'reward-discount');
  row('المبلغ المطلوب دفعه',money(q.due,q.currency),'receipt-total');
  giftBox.replaceChildren();const g=q.gift_offer;
  if(g){const p=el('div',undefined,'gift-offer '+(g.eligible?'eligible':'blocked'));p.append(el('strong',g.kind==='service'?'هدية خدمة: '+g.name:'هدية مالية: '+money(g.amount,q.currency)),el('p',condition(g,q.currency),'muted'));
   if(!g.eligible)p.append(el('p',g.reason==='service_unavailable'?'الخدمة غير متاحة كهدية إضافية في هذا الفرع أو أُضيفت بالفعل إلى الفاتورة.':'الحد الأدنى غير متحقق. تبقى الهدية في حساب الزبون.','gift-rule'));
   else if(g.kind==='service'){const label=el('label',undefined,'checkout-extra gift-confirm'),input=el('input');input.type='checkbox';input.checked=useService;input.setAttribute('aria-label','أؤكد تقديم خدمة الهدية');input.onchange=()=>{useService=input.checked;void updateQuote()};label.append(input,el('span','أؤكد تقديم '+g.name+' مجاناً للزبون'));p.append(label);}
   else p.append(el('p','تم احتساب الخصم تلقائياً.','gift-rule'));
   giftBox.append(p);
  }
 }
 async function updateQuote(){
  if(closed)return;const n=++seq;setDisabled(true);feedback.textContent='جارٍ تحديث الفاتورة…';
  try{const next=await quote();if(closed||n!==seq)return;q=next;if(useService&&(!q.gift_offer?.eligible||q.gift_offer.kind!=='service'||!q.complimentary_service))useService=false;render();feedback.textContent='';setDisabled(false);}
  catch(e){if(n!==seq||closed)return;feedback.textContent=message(e);setDisabled(true);for(const x of modal.querySelectorAll('input'))x.disabled=false;feedback.append(button('إعادة حساب الفاتورة',updateQuote));}
 }
 modal.addEventListener('cancel',e=>{e.preventDefault();close()});modal.append(title,shop,extraBox,giftBox,lines,note,feedback,done,cancel);render();document.body.append(modal);modal.showModal();return true;
}
export function mountRewardSettings(db,shops){
 const form=document.querySelector('#rewardPolicyForm');if(!form)return;
 const {shop,currency,kind,amount,visits,days,enabled,min_total,gift_service}=form.elements,save=form.querySelector('button[type=submit]'),msg=document.querySelector('#rewardPolicyMessage'),sample=document.querySelector('#rewardExample');
 const old=shop.value;shop.replaceChildren(...shops.map(s=>new Option(s.name,s.id)));if(shops.some(s=>s.id===old))shop.value=old;
 let request=0,ready=false,options=[];
 const update=()=>{
  const isService=kind.value==='service';amount.disabled=isService;amount.closest('label')?.toggleAttribute('hidden',isService);gift_service.disabled=!isService;gift_service.required=isService;gift_service.closest('label')?.toggleAttribute('hidden',!isService);amount.max=kind.value==='percent'?'100':'1000000';
  const opt=options.find(x=>x.id===gift_service.value),label=isService?(opt?'خدمة '+opt.name+' مجاناً':'اختر خدمة الهدية'):kind.value==='percent'?amount.value+'٪ من المبلغ المدفوع':money(amount.value,currency.value);
  const min=Math.max(Number(min_total.value)||0,isService?Number(opt?.price)||0:kind.value==='fixed'?Number(amount.value)||0:0);
  sample.textContent=(enabled.checked?'':'البرنامج متوقف — ')+label+' بعد كل '+visits.value+' زيارة مدفوعة؛ صالحة '+days.value+' يوم. تُستخدم مع فاتورة مدفوعة أعلى من '+money(min,currency.value)+(kind.value==='percent'?' وأعلى من قيمة الهدية الفعلية.':'.');
 };
 async function load(){
  const n=++request,s=shop.value,c=currency.value;ready=false;save.disabled=true;msg.textContent='جارٍ تحميل الإعدادات…';if(!s){msg.textContent='أنشئ محلاً أولاً.';return}
  try{const [list,opts]=await Promise.all([rpc(db,'reward_settings',{shop:s}),rpc(db,'reward_options',{shop:s,curr:c})]);if(n!==request)return;options=opts||[];gift_service.replaceChildren(new Option('اختر خدمة مجانية',''),...options.map(x=>new Option(x.name+' — '+x.branch+' ('+money(x.price,c)+')',x.id)));const x=(list||[]).find(p=>p.currency===c);kind.value=x?.reward_kind||'fixed';amount.value=x?.value??200;visits.value=x?.every_visits??1;days.value=x?.valid_days??30;min_total.value=x?.min_invoice??800;gift_service.value=x?.gift_service_id||'';enabled.checked=x?.enabled??false;update();ready=true;save.disabled=false;msg.textContent=x?'الإعدادات محفوظة.':'البرنامج غير مفعّل لهذا المحل والعملة.'}
  catch(e){if(n===request)msg.textContent=message(e);}
 }
 shop.onchange=load;currency.onchange=load;for(const x of [kind,amount,visits,days,enabled,min_total,gift_service])x.oninput=update;
 form.onsubmit=async e=>{e.preventDefault();if(!ready||save.disabled||!form.reportValidity())return;save.disabled=true;const n=request;try{await rpc(db,'reward_save_v2',{shop:shop.value,curr:currency.value,active:enabled.checked,kind:kind.value,reward:kind.value==='service'?0:Number(amount.value),visits:Number(visits.value),days:Number(days.value),min_total:Number(min_total.value),gift_service:kind.value==='service'?gift_service.value:null});if(n===request)msg.textContent='تم حفظ البرنامج. شروط الهدايا الممنوحة سابقاً لا تتغير.';say('تم حفظ برنامج الهدايا')}catch(e){if(n===request)msg.textContent=message(e)}finally{if(n===request)save.disabled=false}};load();
}
export function openWallet(db){
 const list=document.querySelector('#rewardWalletList'),summary=document.querySelector('#rewardWalletSummary'),refreshButton=document.querySelector('#rewardWalletRefresh');if(!list||!summary||!refreshButton)return;
 let data=[],loading=false,showing=null,stopped=false,seen=new Set();
 function popup(g){
  if(showing||stopped||document.hidden||document.querySelector('dialog[open]'))return;showing=g.id;
  const modal=el('dialog',undefined,'reward-dialog reward-celebration');modal.setAttribute('aria-labelledby','giftTitle');
  const particles=el('div',undefined,'reward-confetti');particles.setAttribute('aria-hidden','true');for(let i=0;i<18;i++){const p=el('i');p.style.setProperty('--angle',i*20+'deg');p.style.setProperty('--distance',(68+i%4*15)+'px');p.style.setProperty('--delay',(i%5)*30+'ms');particles.append(p)}
  const present=el('div',undefined,'reward-present');present.setAttribute('aria-hidden','true');present.append(el('div',undefined,'gift-bow'),el('div',undefined,'gift-box'),el('div',undefined,'gift-lid'));
  const title=el('h2','مبروك! حصلت على هدية');title.id='giftTitle';let finishing=false;
  const close=async()=>{if(finishing)return;finishing=true;seen.add(g.id);modal.close();modal.remove();showing=null;try{await rpc(db,'reward_seen',{credit:g.id})}catch{}render();document.querySelector('[data-page=wallet]')?.click();maybePopup()};
  modal.addEventListener('cancel',e=>{e.preventDefault();void close()});modal.append(particles,present,title,el('div',giftLabel(g),'reward-amount'),el('p','هدية على زيارتك القادمة لدى '+g.shop),el('p','صالحة حتى '+date(g.expires_at),'reward-expiry'),el('small',condition(g)),button('رائع! إلى هداياي',close,'primary'));document.body.append(modal);modal.showModal()
 }
 function maybePopup(){const next=data.find(g=>g.status==='available'&&!g.seen&&!seen.has(g.id));if(next)popup(next);else if(!showing&&!document.hidden&&!document.querySelector('dialog[open]'))window.dispatchEvent(new Event('review-ready'))}
 function render(){summary.replaceChildren();list.replaceChildren();const groups=new Map();for(const g of data.filter(x=>x.status==='available'&&x.gift_kind!=='service')){const key=g.shop_id+'|'+g.currency;const v=groups.get(key)||{shop:g.shop,currency:g.currency,amount:0};v.amount+=Number(g.remaining);groups.set(key,v)}
  if(!groups.size&&!data.some(g=>g.status==='available'&&g.gift_kind==='service'))summary.append(el('div','لا توجد هدايا متاحة حالياً.','reward-empty'));else for(const g of groups.values()){const c=el('article',undefined,'reward-balance');c.append(el('span',g.shop),el('strong',money(g.amount,g.currency)),el('small','رصيد الخصم المتاح'));summary.append(c)}
  for(const g of data.filter(x=>x.status==='available'&&x.gift_kind==='service')){const c=el('article',undefined,'reward-balance');c.append(el('span',g.shop),el('strong',giftLabel(g)),el('small','هدية خدمة متاحة'));summary.append(c)}
  if(!data.length){list.append(el('p','ستظهر هدايا الصالونات هنا بعد إتمام حجوزاتك المؤهلة.','muted'));return}
  for(const g of data){const row=el('article',undefined,'reward-wallet-card'),info=el('div'),val=el('div',undefined,'reward-wallet-value');info.append(el('h3',g.shop),el('p','صالحة حتى '+date(g.expires_at),'muted'),el('p',condition(g),'muted'));val.append(el('strong',giftLabel(g)),el('span',g.status==='available'?'متاحة':g.status==='used'?'مستخدمة':'انتهت الصلاحية','gift-status '+g.status));row.append(info,val);list.append(row)}
 }
 async function refresh(){if(loading||stopped)return;loading=true;refreshButton.disabled=true;try{const rows=await rpc(db,'reward_wallet_v2');if(!Array.isArray(rows))throw Error('invalid_response');data=rows;render();maybePopup()}catch(e){if(!data.length)list.textContent='تعذر تحميل الهدايا. أعد المحاولة.';else say('تعذر تحديث الهدايا.')}finally{loading=false;refreshButton.disabled=false}}
 refreshButton.onclick=refresh;const visibility=()=>{if(!document.hidden)refresh()};document.addEventListener('visibilitychange',visibility);const interval=setInterval(()=>{if(!document.hidden)refresh()},12000);refresh();return ()=>{stopped=true;clearInterval(interval);document.removeEventListener('visibilitychange',visibility)}
}

