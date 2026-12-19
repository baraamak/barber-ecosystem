// Money-like discounts; the server is authoritative for all receipt and wallet operations.
const el=(tag,text,cls)=>{const d=document.createElement(tag);if(text!==undefined)d.textContent=text;if(cls)d.className=cls;return d};
export const money=(n,c)=>{try{return new Intl.NumberFormat('ar',{style:'currency',currency:c,currencyDisplay:'name',maximumFractionDigits:2}).format(Number(n))}catch{return Number(n).toFixed(2)+' '+c}};
const date=v=>new Date(v).toLocaleDateString('ar',{dateStyle:'medium'});
const messages={forbidden:'لا تملك صلاحية تنفيذ العملية.',checkout_too_early:'لا يمكن إتمام الحلاقة قبل بدء الموعد.',checkout_quote_changed:'تغيرت قيمة الخصم. أعد فتح الفاتورة قبل تأكيد الدفع.',booking_unavailable:'الحجز لم يعد متاحاً أو تم إتمامه.',missing_booking_price:'لا يوجد سعر محفوظ لهذه الخدمة.',invalid_reward_settings:'تحقق من قيم البرنامج.'};
const message=e=>messages[e?.message]||'تعذر الاتصال أو حفظ العملية. أعد المحاولة.';
const say=t=>{if(typeof toast==='function')toast(t)};
async function rpc(db,name,args){const {data,error}=await db.rpc(name,args);if(error)throw error;return data}
function button(label,cb,cls){const b=el('button',label,cls);b.type='button';b.onclick=cb;return b}
export async function completeVisit(db,id,onDone=()=>{}){
 let q;try{q=await rpc(db,'checkout_quote',{booking:id})}catch(e){say(message(e));return false}
 if(!q||!Number.isFinite(Number(q.due))){say('لم يتم تحميل الفاتورة.');return false}
 const modal=el('dialog',undefined,'reward-dialog checkout-dialog');modal.setAttribute('aria-labelledby','checkoutTitle');
 const title=el('h2','إتمام الحلاقة');title.id='checkoutTitle';
 const lines=el('div',undefined,'receipt-lines');
 for(const [label,val,cls] of [['سعر الخدمة',q.gross,''],['خصم من الهدية السابقة',q.discount,'reward-discount'],['المبلغ المطلوب دفعه',q.due,'receipt-total']]){const line=el('div',undefined,cls);line.append(el('span',label),el('strong',money(val,q.currency)));lines.append(line)}
 const note=el('p',q.customer_booked?'بعد التأكيد تُسجل الفاتورة ويُمنح الزبون هدية إذا حقق شروط البرنامج.':'هذا الحجز غير صادر من حساب الزبون، لذلك لا يمنح هدية مالية.','muted');
 const feedback=el('p','','checkout-feedback');feedback.setAttribute('aria-live','polite');let busy=false;
 const done=button('تأكيد استلام المبلغ وإتمام الحلاقة',async()=>{if(busy)return;busy=true;done.disabled=true;cancel.disabled=true;feedback.textContent='جارٍ حفظ الفاتورة…';try{
 const res=await rpc(db,'checkout_complete',{booking:id,expected_due:Number(q.due),expected_discount:Number(q.discount)});modal.close();modal.remove();say(Number(res?.reward)>0?'تم منح الزبون '+money(res.reward,res.currency):'تم حفظ الفاتورة وإتمام الحلاقة');try{await onDone(res)}catch{say('تمت الحلاقة، حدّث القائمة.')}
 }catch(e){feedback.textContent=message(e);busy=false;done.disabled=false;cancel.disabled=false}},'primary');
 const close=()=>{if(!busy){modal.close();modal.remove()}};const cancel=button('رجوع',close);
 modal.addEventListener('cancel',e=>{e.preventDefault();close()});modal.append(title,el('p',q.shop,'muted'),lines,note,feedback,done,cancel);document.body.append(modal);modal.showModal();return true
}
export function mountRewardSettings(db,shops){
 const form=document.querySelector('#rewardPolicyForm');if(!form)return;
 const {shop,currency,kind,amount,visits,days,enabled}=form.elements, save=form.querySelector('button[type=submit]'),msg=document.querySelector('#rewardPolicyMessage'),sample=document.querySelector('#rewardExample');
 const old=shop.value;shop.replaceChildren(...shops.map(s=>new Option(s.name,s.id)));if(shops.some(s=>s.id===old))shop.value=old;
 let request=0,ready=false;
 const update=()=>{amount.max=kind.value==='percent'?'100':'1000000';sample.textContent=(enabled.checked?'':'البرنامج متوقف — ')+(kind.value==='percent'?amount.value+'٪ من المبلغ المدفوع':money(amount.value,currency.value))+' بعد كل '+visits.value+' زيارة مدفوعة مؤهلة؛ صالحة '+days.value+' يوم.'};
 async function load(){const seq=++request,s=shop.value,c=currency.value;ready=false;save.disabled=true;msg.textContent='جارٍ تحميل الإعدادات…';if(!s){msg.textContent='أنشئ محلاً أولاً.';return}try{const list=await rpc(db,'reward_settings',{shop:s});if(seq!==request)return;const x=(list||[]).find(p=>p.currency===c);kind.value=x?.reward_kind||'fixed';amount.value=x?.value??200;visits.value=x?.every_visits??1;days.value=x?.valid_days??30;enabled.checked=x?.enabled??false;update();ready=true;save.disabled=false;msg.textContent=x?'الإعدادات محفوظة.':'البرنامج غير مفعّل لهذا المحل والعملة.'}catch(e){if(seq===request)msg.textContent=message(e)}}
 shop.onchange=load;currency.onchange=load;for(const x of [kind,amount,visits,days,enabled])x.oninput=update;
 form.onsubmit=async e=>{e.preventDefault();if(!ready||save.disabled||!form.reportValidity())return;save.disabled=true;const seq=request;try{await rpc(db,'reward_save',{shop:shop.value,curr:currency.value,active:enabled.checked,kind:kind.value,reward:Number(amount.value),visits:Number(visits.value),days:Number(days.value)});if(seq===request)msg.textContent='تم حفظ السياسة. الهدايا السابقة تحتفظ بقيمتها وصلاحيتها.';say('تم حفظ برنامج الهدايا')}catch(e){if(seq===request)msg.textContent=message(e)}finally{if(seq===request)save.disabled=false}};load()
}
export function openWallet(db){
 const list=document.querySelector('#rewardWalletList'),summary=document.querySelector('#rewardWalletSummary'),refreshButton=document.querySelector('#rewardWalletRefresh');if(!list||!summary||!refreshButton)return;
 let data=[],loading=false,showing=null,stopped=false,seen=new Set();
 function popup(g){
  if(showing||stopped||document.hidden)return;showing=g.id;
  const modal=el('dialog',undefined,'reward-dialog reward-celebration');modal.setAttribute('aria-labelledby','giftTitle');
  const particles=el('div',undefined,'reward-confetti');particles.setAttribute('aria-hidden','true');for(let i=0;i<18;i++){const p=el('i');p.style.setProperty('--angle',i*20+'deg');p.style.setProperty('--distance',(68+i%4*15)+'px');p.style.setProperty('--delay',(i%5)*30+'ms');particles.append(p)}
  const present=el('div',undefined,'reward-present');present.setAttribute('aria-hidden','true');present.append(el('div',undefined,'gift-bow'),el('div',undefined,'gift-box'),el('div',undefined,'gift-lid'));
  const title=el('h2','مبروك! حصلت على هدية');title.id='giftTitle';let finishing=false;
  const close=async()=>{if(finishing)return;finishing=true;seen.add(g.id);modal.close();modal.remove();showing=null;try{await rpc(db,'reward_seen',{credit:g.id})}catch{}render();document.querySelector('[data-page=wallet]')?.click();maybePopup()};
  modal.addEventListener('cancel',e=>{e.preventDefault();void close()});modal.append(particles,present,title,el('div',money(g.remaining,g.currency),'reward-amount'),el('p','خصم على حلاقتك القادمة لدى '+g.shop),el('p','صالحة حتى '+date(g.expires_at),'reward-expiry'),el('small','تُخصم تلقائياً من فاتورتك المقبلة عند حجز موعد عبر التطبيق.'),button('رائع! إلى هداياي',close,'primary'));document.body.append(modal);modal.showModal()
 }
 function maybePopup(){const next=data.find(g=>g.status==='available'&&!g.seen&&!seen.has(g.id));if(next)popup(next)}
 function render(){summary.replaceChildren();list.replaceChildren();const groups=new Map();for(const g of data.filter(x=>x.status==='available')){const key=g.shop_id+'|'+g.currency;const v=groups.get(key)||{shop:g.shop,currency:g.currency,amount:0};v.amount+=Number(g.remaining);groups.set(key,v)}
  if(!groups.size)summary.append(el('div','لا يوجد رصيد خصم متاح حالياً.','reward-empty'));else for(const g of groups.values()){const c=el('article',undefined,'reward-balance');c.append(el('span',g.shop),el('strong',money(g.amount,g.currency)),el('small','رصيد الخصم المتاح'));summary.append(c)}
  if(!data.length){list.append(el('p','ستظهر هدايا الصالونات هنا بعد إتمام حجوزاتك المؤهلة.','muted'));return}
  for(const g of data){const row=el('article',undefined,'reward-wallet-card'),info=el('div'),val=el('div',undefined,'reward-wallet-value');info.append(el('h3',g.shop),el('p','صالحة حتى '+date(g.expires_at),'muted'));val.append(el('strong',money(g.remaining,g.currency)),el('span',g.status==='available'?'متاحة':g.status==='used'?'مستخدمة':'انتهت الصلاحية','gift-status '+g.status));row.append(info,val);list.append(row)}
 }
 async function refresh(){if(loading||stopped)return;loading=true;refreshButton.disabled=true;try{const rows=await rpc(db,'reward_wallet');if(!Array.isArray(rows))throw Error('invalid_response');data=rows;render();maybePopup()}catch(e){if(!data.length)list.textContent='تعذر تحميل الهدايا. أعد المحاولة.';else say('تعذر تحديث الهدايا.')}finally{loading=false;refreshButton.disabled=false}}
 refreshButton.onclick=refresh;const visibility=()=>{if(!document.hidden)refresh()};document.addEventListener('visibilitychange',visibility);const interval=setInterval(()=>{if(!document.hidden)refresh()},12000);refresh();return ()=>{stopped=true;clearInterval(interval);document.removeEventListener('visibilitychange',visibility)}
}
