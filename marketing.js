import {el} from './salon-shared.js?v=021';
const kinds={placement:'الظهور المميز',rewards:'ترويج برنامج الهدايا'};
const states={active:'نشطة',ineligible:'متوقفة عن الظهور — تحقق من إعدادات الفرع والهدايا',expired:'منتهية',stopped:'موقوفة'};
const errors={not_authorized:'لا تملك صلاحية إدارة الفرع.',branch_not_ready:'انشر صفحة الصالون وحدد موقع الفرع أولاً.',reward_required:'فعّل برنامج هدايا صالح أولاً.',campaign_exists:'لديك حملة لم تنتهِ لهذا الفرع. أوقفها قبل إنشاء حملة جديدة.',invalid_campaign:'تحقق من المدة والمسافة.'};
export function mountMarketing(db,root){
 const form=root.querySelector('form'),branch=form.elements.branch,kind=form.elements.kind,radius=form.elements.radius,days=form.elements.days,submit=form.querySelector('[type=submit]'),message=root.querySelector('[role=status]'),list=root.querySelector('#adCampaigns'),refreshButton=root.querySelector('#adRefresh'),hint=root.querySelector('#adEligibility');
 let records=[],campaigns=[],busy=false,seq=0;
 function reflect(){
  const b=records.find(x=>x.id===branch.value),active=campaigns.some(c=>c.branch_id===branch.value&&['active','ineligible'].includes(c.state));
  hint.textContent=!b?'أنشئ فرعاً أولاً.':!b.eligible?'انشر صفحة الصالون وحدد موقع الفرع في قسم المحلات والفروع.':active?'توجد حملة جارية للفرع. أوقفها أولاً.':kind.value==='rewards'&&!b.reward_ready?'فعّل برنامج الهدايا أولاً.':'ستظهر الحملة فقط للباحثين داخل نطاق الفرع.';
  for(const e of form.elements)e.disabled=busy||!records.length;
  submit.disabled=busy||!b?.eligible||active||(kind.value==='rewards'&&!b?.reward_ready);refreshButton.disabled=busy;
 }
 function draw(){
  list.replaceChildren();
  if(!campaigns.length)list.append(el('p','لا توجد حملات تسويقية بعد.','muted'));
  for(const c of campaigns){
   const card=el('article',null,'card ad-history-card'),header=el('div',null,'ad-history-head');
   header.append(el('strong',c.shop+' · '+c.branch),el('span',states[c.state]||c.state,'ad-state ad-'+c.state));
   card.append(header,el('p',kinds[c.kind]+' · '+c.radius_km+' كم · حتى '+new Date(c.ends_at).toLocaleString('ar'),'muted'));
   const stats=el('div',null,'ad-stats');
   for(const [label,value] of [['ظهور في نتائج البحث',c.impressions],['نقرات على الإعلان',c.clicks],['حجوزات من الإعلان',c.bookings],['زيارات مدفوعة مكتملة',c.completed]]){
    const item=el('div');item.append(el('strong',Number(value||0).toLocaleString('ar')),el('small',label));stats.append(item);
   }
   card.append(stats);
   if(['active','ineligible'].includes(c.state)){
    const stop=el('button','إنهاء الحملة');stop.type='button';stop.disabled=busy;stop.onclick=async()=>{
     if(busy||!confirm('هل تريد إنهاء هذه الحملة؟ لن يتم استئنافها.'))return;
     busy=true;reflect();draw();
     try{const {error}=await db.rpc('local_ad_stop',{campaign:c.id});if(error)throw error;await refresh();message.textContent='تم إنهاء الحملة.';}
     catch(e){message.textContent=errors[e.message]||'تعذر إيقاف الحملة.';}
     finally{busy=false;reflect();draw();}
    };card.append(stop);
   }
   list.append(card);
  }
 }
 async function refresh(){
  const current=++seq,old=branch.value;submit.disabled=true;message.textContent='جارٍ تحميل الحملات…';
  try{const {data,error}=await db.rpc('local_ad_settings');if(error)throw error;if(current!==seq)return;
   records=data?.branches||[];campaigns=data?.campaigns||[];
   branch.replaceChildren(...records.map(b=>new Option(b.shop+' / '+b.branch,b.id)));if(records.some(b=>b.id===old))branch.value=old;
   if(!records.length)branch.append(new Option('لا توجد فروع',''));message.textContent='';
  }catch{if(current!==seq)return;records=[];campaigns=[];branch.replaceChildren(new Option('تعذر تحميل الفروع',''));message.textContent='تعذر تحميل الحملات. حاول تحديث الصفحة.';}
  reflect();draw();
 }
 branch.onchange=kind.onchange=reflect;refreshButton.onclick=()=>void refresh();
 form.onsubmit=async e=>{
  e.preventDefault();if(busy||submit.disabled)return;
  const params={branch:branch.value,kind:kind.value,radius_km:Number(radius.value),days:Number(days.value)};
  busy=true;reflect();draw();message.textContent='جارٍ إنشاء حملة تجريبية…';
  try{const {error}=await db.rpc('local_ad_start',params);if(error)throw error;await refresh();message.textContent='تم إطلاق الحملة التجريبية بدون دفع.';}
  catch(e){message.textContent=errors[e.message]||'تعذر إطلاق الحملة. حاول مجدداً.';}
  finally{busy=false;reflect();draw();}
 };
 return refresh;
}
