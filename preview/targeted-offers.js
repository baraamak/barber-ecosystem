import {el} from './salon-shared.js?v=019';
export const offerNames={first_visit:'الزيارة الأولى',return_20:'عودة بعد 20 يوماً',return_30:'عودة بعد 30 يوماً',quiet_hours:'ساعات الهدوء'};
const messages={not_authorized:'لا تملك صلاحية إدارة الفرع.',branch_not_ready:'فعّل ظهور الفرع في الدليل أولاً.',invalid_offer_campaign:'تحقق من نسبة الخصم والساعات والمنطقة الزمنية.',campaign_exists:'هناك حملة جارية من النوع نفسه لهذا الفرع.'};
export function mountTargetedOffers(db,root){
 const f=root.querySelector('form'),branch=f.elements.branch,kind=f.elements.kind,pct=f.elements.percent,days=f.elements.days,start=f.elements.start_hour,end=f.elements.end_hour,tz=f.elements.time_zone,windowFields=root.querySelector('#quietFields'),save=f.querySelector('[type=submit]'),msg=root.querySelector('[role=status]'),list=root.querySelector('#targetedCampaigns'),refreshButton=root.querySelector('#targetedRefresh');
 let branches=[],campaigns=[],busy=false,seq=0,loading=false;
 tz.value=Intl.DateTimeFormat().resolvedOptions().timeZone||'Europe/Istanbul';
 function reflect(){
  const quiet=kind.value==='quiet_hours',b=branches.find(x=>x.id===branch.value);
  windowFields.hidden=!quiet;
  for(const e of f.elements)e.disabled=busy||loading||!branches.length;
  start.disabled=end.disabled=tz.disabled=!quiet||busy||loading||!branches.length;
  save.disabled=busy||loading||!b?.eligible;refreshButton.disabled=busy||loading;
 }
 function draw(){
  list.replaceChildren();
  if(!campaigns.length)list.append(el('p','لا توجد عروض موجهة بعد.','muted'));
  for(const c of campaigns){
   const card=el('article',null,'card ad-history-card'),h=el('div',null,'ad-history-head');
   h.append(el('strong',c.shop+' · '+c.branch),el('span',({active:'نشط',stopped:'موقوف',expired:'منتهٍ',ineligible:'لا يظهر حالياً'})[c.state],'ad-state ad-'+c.state));
   card.append(h,el('p',offerNames[c.kind]+' · خصم '+c.percent+'% · حتى '+new Date(c.ends_at).toLocaleString('ar'),'muted'));
   if(c.kind==='quiet_hours')card.append(el('p',String(c.start_hour).padStart(2,'0')+':00 – '+String(c.end_hour).padStart(2,'0')+':00 · '+c.time_zone,'muted'));
   const stats=el('div',null,'ad-stats targeted-stats');
   for(const [name,val] of [['حجوزات العرض',c.bookings],['زيارات مدفوعة مكتملة',c.completed],['حجوزات ملغاة',c.cancelled]]){
    const unit=el('div');unit.append(el('strong',Number(val||0).toLocaleString('ar')),el('small',name));stats.append(unit);
   }
   card.append(stats);
   if(['active','ineligible'].includes(c.state)){const b=el('button','إنهاء العرض');b.type='button';b.disabled=busy;b.onclick=async()=>{
    if(busy||!confirm('إنهاء العرض للحجوزات الجديدة؟ لن تتغير أسعار الحجوزات المؤكدة.'))return;
    busy=true;reflect();draw();
    try{const {error}=await db.rpc('booking_offer_stop',{campaign:c.id});if(error)throw error;await refresh();msg.textContent='تم إنهاء العرض.';}
    catch(e){msg.textContent=messages[e.message]||'تعذر إنهاء العرض.';}finally{busy=false;reflect();draw();}
   };card.append(b)}
   list.append(card);
  }
 }
 async function refresh(){
  const n=++seq,old=branch.value;loading=true;reflect();msg.textContent='جارٍ تحميل العروض…';
  try{const {data,error}=await db.rpc('booking_offer_settings');if(error)throw error;if(n!==seq)return;
   branches=data?.branches||[];campaigns=data?.campaigns||[];branch.replaceChildren(...branches.map(b=>new Option(b.shop+' / '+b.branch+(b.eligible?'':' (غير مدرج)'),b.id)));if(branches.some(b=>b.id===old))branch.value=old;
   if(!branches.length)branch.append(new Option('أنشئ فرعاً أولاً',''));msg.textContent='';
  }catch{if(n!==seq)return;branches=[];campaigns=[];branch.replaceChildren(new Option('تعذر تحميل الفروع',''));msg.textContent='تعذر تحميل العروض.'}
  finally{if(n===seq){loading=false;reflect();draw()}}
 }
 f.onsubmit=async e=>{
  e.preventDefault();if(save.disabled||busy||!f.reportValidity())return;
  const quiet=kind.value==='quiet_hours',params={branch:branch.value,kind:kind.value,percent:Number(pct.value),days:Number(days.value),start_hour:quiet?Number(start.value):null,end_hour:quiet?Number(end.value):null,time_zone:quiet?tz.value.trim():null};
  if(quiet&&params.start_hour>=params.end_hour){msg.textContent='يجب أن تكون ساعة النهاية بعد البداية في اليوم نفسه.';return;}
  busy=true;reflect();draw();msg.textContent='جارٍ حفظ العرض…';
  try{const {error}=await db.rpc('booking_offer_start',params);if(error)throw error;await refresh();msg.textContent='تم إطلاق العرض. يطبّق على الحجوزات المؤهلة الجديدة.';}
  catch(e){msg.textContent=messages[e.message]||'تعذر حفظ العرض.';}finally{busy=false;reflect();draw();}
 };
 kind.onchange=branch.onchange=reflect;refreshButton.onclick=()=>void refresh();
 return refresh;
}
