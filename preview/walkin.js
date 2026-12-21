import {el,price} from './salon-shared.js?v=023';
const label=(t,control)=>{const l=el('label',t);l.append(control);return l};
const button=(t,fn,cls)=>{const b=el('button',t,cls);b.type='button';b.onclick=fn;return b};
const messages={active_booking:'لديك موعد أو زيارة نشطة. أكملها من مواعيدي أولاً.',barber_busy:'الحلاق لديه موعد متداخل؛ اتفق معه على وقت آخر أو اختر حلاقاً آخر.',verified_customer_required:'أكد بريدك الإلكتروني وسجّل الدخول بحساب زبون.',invoice_changed:'تغيرت الفاتورة أو انتهت صلاحيتها. اطلب من الحلاق إعادة إرسالها.',checkout_quote_changed:'تغير السعر أو الهدية. اطلب من الحلاق إرسال الفاتورة من جديد.',visit_unavailable:'الفرع أو الخدمة أو الحلاق غير متاح حالياً.',not_authorized:'لا تملك صلاحية اعتماد هذه الفاتورة.'};
const say=e=>messages[e?.message]||'تعذر تنفيذ الطلب. تحقق من الاتصال وأعد المحاولة.';
async function rpc(db,name,args={}){const {data,error}=await db.rpc(name,args);if(error)throw error;return data}
const states={open:'بانتظار إتمام الخدمة من الحلاق',awaiting:'بانتظار تأكيدك',declined:'أرسلت ملاحظة للحلاق لإعادة الفاتورة',done:'تم تأكيد الخدمة والفاتورة',expired:'انتهت مهلة التأكيد؛ اطلب إعادة إرسالها',cancelled:'ملغاة',no_show:'لم يحضر'};
export function mountWalkin(db,root,{shop=null,branch=null,go=()=>{},autoOpen=false}={}){
 root.replaceChildren();const header=el('div',null,'head'),intro=el('div');intro.append(el('h1','زياراتي المباشرة'),el('small','تسجيل زيارة من دون حجز مسبق'));header.append(intro);
 const status=el('p','','muted');status.setAttribute('role','status');
 const checkin=el('section',null,'card walkin-form'),visits=el('section',null,'card walkin-list'),list=el('div');
 visits.append(el('h2','زياراتك وفواتيرك'),list);root.append(header,checkin,status,visits);
 const nav=document.querySelector('[data-page=walkin]');let busy=false,refreshing=false,stopped=false,modal=null,modalToken=null,offered=new Set(),options=null;
 const refreshButton=button('تحديث',()=>void refresh());header.append(refreshButton);
 function line(container,title,value){const row=el('div',null,'walkin-line');row.append(el('span',title),el('strong',value));container.append(row)}
 function showInvoice(row){
  if(!row.token||!row.invoice||modal||document.querySelector('dialog[open]'))return;
  offered.add(row.token);modalToken=row.token;const d=modal=el('dialog',null,'reward-dialog walkin-invoice');const title=el('h2','هل استلمت الخدمة؟');title.id='walkinInvoiceTitle';d.setAttribute('aria-labelledby',title.id);
  const info=el('p',row.shop+' · '+row.barber,'muted'),lines=el('div',null,'receipt-lines'),q=row.invoice;
  line(lines,row.service||'الخدمة الأساسية',price(q.base??q.gross,q.currency));for(const extra of q.extras||[])line(lines,extra.name,price(extra.price,q.currency));
  if(q.complimentary_service)line(lines,'خدمة هدية: '+q.complimentary_service.name,'مجاناً');
  if(Number(q.discount)>0)line(lines,'الخصم',price(q.discount,q.currency));
  line(lines,'المبلغ المدفوع',price(q.due,q.currency));const feedback=el('p','','muted');feedback.setAttribute('role','status');
  const close=()=>{if(busy)return;d.close();d.remove();modal=null;modalToken=null};d.addEventListener('cancel',e=>{e.preventDefault();close()});
  const confirmBtn=button('نعم، استلمت الخدمة ودفعت المبلغ',()=>void answer(true),'primary'),rejectBtn=button('الفاتورة غير صحيحة',()=>void answer(false)),later=button('لاحقاً',close);
  async function answer(accepted){
   if(busy)return;busy=true;for(const b of [confirmBtn,rejectBtn,later])b.disabled=true;feedback.textContent='جارٍ التحقق…';
   try{const r=await rpc(db,'walkin_confirm',{booking:row.id,token:row.token,accepted});busy=false;close();
    status.textContent=accepted?(Number(r?.reward)>0?'تم التأكيد! حصلت على هدية لزيارتك القادمة.':'تم تأكيد الخدمة وحفظ الفاتورة.'):'تم رفض الفاتورة. اطلب من الحلاق تصحيحها.';
    window.dispatchEvent(new Event('walkin-change'));if(accepted){document.querySelector('#rewardWalletRefresh')?.click();}await refresh();
   }catch(e){feedback.textContent=say(e);busy=false;for(const b of [confirmBtn,rejectBtn,later])b.disabled=false;}
  }
  d.append(title,info,lines,el('p','أكد فقط إذا أنجز الحلاق الخدمة ودفعت المبلغ الموضح. لا يُخصم مبلغ من بطاقتك هنا.','muted'),feedback,confirmBtn,rejectBtn,later);document.body.append(d);d.showModal();
 }
 function draw(rows){
  list.replaceChildren();if(!rows.length)list.append(el('p','لا توجد زيارات مباشرة مسجلة بعد.','muted'));
  const pending=rows.filter(r=>r.state==='awaiting'&&r.token);if(nav)nav.textContent=pending.length?'زياراتي ('+pending.length+')':'زياراتي';
  for(const row of rows){const card=el('article',null,'walkin-record');card.append(el('h3',row.shop),el('p',[row.branch,row.service,row.barber].filter(Boolean).join(' · '),'muted'),el('strong',states[row.state]||row.state));
   if(row.invoice&&row.token){card.append(el('p','المبلغ: '+price(row.invoice.due,row.invoice.currency)),button('عرض الفاتورة وتأكيدها',()=>showInvoice(row),'primary'));}
   if(['open','declined','expired'].includes(row.state))card.append(button('فتح مواعيدي',()=>go('schedule')));
   list.append(card);
  }
  if(autoOpen&&!document.hidden&&!modal){const pendingRow=pending.find(r=>!offered.has(r.token));if(pendingRow)showInvoice(pendingRow);}
 }
 async function refresh(){if(refreshing||stopped)return;refreshing=true;try{const rows=await rpc(db,'walkin_list');if(Array.isArray(rows))draw(rows)}catch{if(!list.children.length)list.textContent='تعذر تحميل الزيارات. اضغط تحديث.'}finally{refreshing=false;}}
 async function loadOptions(){
  checkin.replaceChildren(el('h2','أنا في الصالون الآن'));
  if(!shop){checkin.append(el('p','امسح QR الصالون أو ادخل إلى صفحته واضغط تسجيل زيارة مباشرة.','muted'),button('اكتشاف المحلات',()=>go('discover')));return;}
  try{options=await rpc(db,'walkin_options',{shop});if(!options)throw Error('visit_unavailable');
   checkin.replaceChildren(el('h2',options.name),el('p','اختر الفرع والحلاق والخدمة التي اتفقت عليها مع الحلاق.','muted'));
   const form=el('form',null,'salon-owner-form'),b=el('select'),s=el('select'),h=el('select'),submit=el('button','تسجيل زيارتي الآن','primary');submit.type='submit';for(const x of [b,s,h])x.required=true;
   const branches=options.branches||[];b.replaceChildren(...branches.map(x=>new Option(x.name+(x.city?' · '+x.city:''),x.id)));if(branches.some(x=>x.id===branch))b.value=branch;
   function change(){const selected=branches.find(x=>x.id===b.value);s.replaceChildren(new Option('اختر الخدمة',''),...(selected?.services||[]).map(x=>new Option(x.name+' · '+price(x.price,x.currency),x.id)));h.replaceChildren(new Option('اختر الحلاق',''),...(selected?.barbers||[]).map(x=>new Option(x.name,x.id)));if(selected?.services?.length===1)s.selectedIndex=1;if(selected?.barbers?.length===1)h.selectedIndex=1;submit.disabled=!selected?.services?.length||!selected?.barbers?.length;}
   b.onchange=change;change();form.append(label('الفرع',b),label('الخدمة',s),label('الحلاق',h),submit);checkin.append(form,button('أريد حجز موعد لاحقاً',()=>go('discover')));
   form.onsubmit=async e=>{e.preventDefault();if(busy||submit.disabled)return;busy=true;submit.disabled=true;status.textContent='جارٍ تسجيل الزيارة…';try{
    await rpc(db,'walkin_create',{shop,branch:b.value,service:s.value,barber:h.value});status.textContent='تم تسجيل الزيارة. سيظهر الطلب لدى الحلاق، وبعد الدفع ستصلك الفاتورة لتأكيدها.';autoOpen=true;window.dispatchEvent(new Event('walkin-change'));await refresh();
   }catch(e){status.textContent=say(e)}finally{busy=false;submit.disabled=false;}};
  }catch(e){checkin.append(el('p',say(e),'muted'),button('إعادة المحاولة',()=>void loadOptions()));}
 }
 void loadOptions();void refresh();const timer=setInterval(()=>{if(!document.hidden)void refresh()},10000);const visibility=()=>{if(!document.hidden)void refresh()};document.addEventListener('visibilitychange',visibility);
 return ()=>{stopped=true;clearInterval(timer);document.removeEventListener('visibilitychange',visibility);};
}
