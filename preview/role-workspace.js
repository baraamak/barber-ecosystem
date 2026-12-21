import {completeVisit} from './rewards.js?v=023';
// Role-specific booking workspace. The server remains the authority for every mutation.
export async function openWorkspace(db, role, go, selectedSalon=null, selectedBranch=null) {
  const customer = role === 'customer';
  const agenda = document.querySelector('#agenda');
  const directory = document.querySelector('#directory');
  const discoverActions = document.querySelector('#discoverActions');
  const scheduleActions = document.querySelector('#scheduleActions');
  const errors = {
    offer_quote_changed: 'تغير سعر العرض أو انتهى. حدّث المواعيد وتأكد من السعر الجديد قبل الحجز.',
    active_booking: 'لديك موعد نشط. أكمله أو ألغِه قبل حجز موعد جديد.',
    slot_taken: 'حُجز هذا الوقت للتو. اختر موعداً آخر.',
    invalid_offer: 'اختر خدمة من فرعك وموعداً خلال الساعات الـ٧٢ القادمة.',
    booking_unavailable: 'لم يعد الموعد نشطاً.',
    customer_required: 'الحجز متاح لحسابات الزبائن فقط.',
    '23P01': 'هذا الحلاق لديه موعد متداخل. اختر وقتاً آخر.',
    '23505': 'يوجد حجز نشط بالفعل أو أن الوقت لم يعد متاحاً.'
  };
  const say = message => { if (typeof toast === 'function') toast(message); };
  const displayDate = value => new Date(value).toLocaleString('ar', {dateStyle:'medium',timeStyle:'short'});
  const node = (tag, label, cls) => {
    const e = document.createElement(tag);
    if (label != null) e.textContent = label;
    if (cls) e.className = cls;
    return e;
  };
  const errorMessage = e => errors[e?.message] || errors[e?.code] || 'تعذر تنفيذ الطلب. حدّث القائمة وتحقق من الاتصال.';
  let rows = [], agendaReady = false, activeBooking = false, busy = false, timesReady = false;
  let agendaRequest = 0, timesRequest = 0;
  const bookingState = node('p', 'جارٍ التحقق من مواعيدك…', 'booking-state');
  const search = node('input');
  search.type='search'; search.placeholder='ابحث عن صالون أو حلاق أو خدمة';
  search.setAttribute('aria-label','البحث في المواعيد');
  const city = node('select');
  city.setAttribute('aria-label','المدينة');
  const service = node('select');
  service.setAttribute('aria-label','الخدمة');
  const offerFilter = node('select');offerFilter.setAttribute('aria-label','العروض');offerFilter.replaceChildren(new Option('كل المواعيد',''),new Option('العروض فقط','offers'));
 const prefBox=document.querySelector('#marketingPreferences'),pref=document.querySelector('#marketingOptIn'),prefStatus=document.querySelector('#marketingPrefStatus'),alert=document.querySelector('#marketingAlert');
 let optedIn=false;
 const offerLabels={first_visit:'عرض الزيارة الأولى',return_20:'عرض العودة',return_30:'عرض العودة',quiet_hours:'عرض ساعات الهدوء'};
 function showAlert(){
  if(!alert)return;const total=rows.filter(r=>r.offer_id).length;alert.hidden=!optedIn||!timesReady||!total;
  alert.replaceChildren();if(!alert.hidden){alert.append(node('strong','عروض مناسبة لك'),node('p',total+' موعد متاح بسعر مخفض ضمن نتائج الحجز.','muted'),button('عرض المواعيد المخفضة',async()=>{offerFilter.value='offers';renderDirectory();}));}
 }
 async function setupPreference(){
  if(!pref||!prefBox)return;prefBox.hidden=false;pref.disabled=true;
  try{optedIn=Boolean(await rpc('marketing_preference',{}));pref.checked=optedIn;pref.disabled=false;showAlert();}
  catch{prefStatus.textContent='تعذر تحميل التفضيلات. أعد فتح التطبيق.';return;}
  pref.onchange=async()=>{const desired=pref.checked;pref.disabled=true;try{optedIn=Boolean(await rpc('marketing_preference',{enabled:desired}));prefStatus.textContent=optedIn?'التنبيهات داخل التطبيق مفعّلة.':'تم إيقاف التنبيهات التسويقية.';}catch{prefStatus.textContent='تعذر حفظ التفضيل.';}finally{pref.checked=optedIn;pref.disabled=false;showAlert();}};
 }
 const count = node('p', '', 'muted');
  count.setAttribute('aria-live','polite');
  const filters = node('div', null, 'booking-filters');
  filters.append(search,city,service,offerFilter);
  const normalize = text => String(text ?? '').normalize('NFKC').toLocaleLowerCase('ar').trim();
  function setOptions(select, label, values) {
    const old=select.value;
    select.replaceChildren(new Option(label,''), ...[...new Set(values.filter(Boolean))].sort((a,b)=>a.localeCompare(b,'ar')).map(v=>new Option(v,v)));
    if ([...select.options].some(o=>o.value===old)) select.value=old;
  }
  function button(label, run, cls) {
    const b = node('button',label,cls);
    b.type='button';
    b.onclick=async()=>{
      if (b.disabled) return;
      b.disabled=true;
      try { await run(); }
      catch(e){ say(errorMessage(e)); }
      finally { b.disabled=false; }
    };
    return b;
  }
  function card(title, detail) {
    const e=node('article',null,'card agenda-card');
    e.append(node('h3',title),node('p',detail,'muted'));
    return e;
  }
  async function rpc(name,args) {
    const {data,error}=await db.rpc(name,args);
    if(error) throw error;
    return data;
  }
  function renderDirectory(){
    if(!customer) return;
    bookingState.textContent = !agendaReady ? 'تعذر التحقق من حالة الحجز أو يجري تحميلها. حدّث المواعيد قبل الحجز.' : activeBooking ? 'لديك موعد نشط. يمكنك إدارته أو إلغاؤه من مواعيدي.' : busy ? 'جارٍ تأكيد طلبك…' : 'اختر الموعد المناسب لك.';
    if(!timesReady) return;
    const q=normalize(search.value);
    const matches=rows.filter(r=>
      (!city.value || r.city===city.value) &&
      (!service.value || r.service===service.value) &&
      (offerFilter.value!=='offers' || !!r.offer_id) &&
      (!q || normalize([r.shop,r.branch,r.city,r.service,r.barber].join(' ')).includes(q))
    ).sort((a,b)=>Date.parse(a.starts_at)-Date.parse(b.starts_at));
    directory.replaceChildren();
    count.textContent=matches.length+' موعد متاح';
    if(!matches.length) {
      directory.append(node('p',rows.length?'لا توجد نتائج مطابقة. غيّر البحث أو الفلاتر.':'لا توجد أوقات منشورة خلال الأيام الثلاثة القادمة.','muted'));
      return;
    }
    for(const row of matches){
      const e=card([row.shop,row.branch].filter(Boolean).join(' · '),[row.city,row.service,row.barber].filter(Boolean).join(' · '));
      const details=node('div',null,'slot-details');
      details.append(node('strong',displayDate(row.starts_at)),node('span',row.price+' '+row.currency,'slot-price'));
      if(row.offer_id){e.append(node('span',offerLabels[row.offer_kind]+' · خصم '+row.offer_percent+'%','ad-badge'));details.append(node('s',row.regular_price+' '+row.currency,'muted'));}
      e.append(details);
      const book=button('حجز الموعد',async()=>{
        if(busy || !agendaReady || activeBooking) return;
        if(!confirm('تأكيد '+row.service+' مع '+row.barber+' في '+displayDate(row.starts_at)+' مقابل '+row.price+' '+row.currency+'؟'))return;
        busy=true;renderDirectory();
        try{
          const params={slot:row.id,expected_price:Number(row.price),offer:row.offer_id??null};
          try{const a=JSON.parse(localStorage.getItem('barber.adReferral.v1')||'null');const uuid=v=>typeof v==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v);
           if(a&&Date.now()-a.at>=0&&Date.now()-a.at<86400000&&uuid(a.campaign)&&uuid(a.viewer)){params.ad_campaign=a.campaign;params.ad_viewer=a.viewer;}
          }catch{}
          await rpc('mobile_book_with_offer',params);
          try{localStorage.removeItem('barber.adReferral.v1')}catch{}
          // Block another booking immediately, even if the following read fails.
          activeBooking=true;
          say('تم تأكيد موعدك');go('schedule');
        }catch(e){say(errorMessage(e));}
        finally{await Promise.all([refreshAgenda(),refreshTimes()]);busy=false;renderDirectory();}
      },'primary slot-book');
      book.disabled=busy||!agendaReady||activeBooking;
      e.append(book);directory.append(e);
    }
  }
  async function refreshAgenda(){
    const request=++agendaRequest;
    agendaReady=false;
    agenda.textContent='جارٍ تحميل المواعيد…';
    renderDirectory();
    try{
      const list=await rpc('mobile_agenda');
      if(request!==agendaRequest)return;
      if(!Array.isArray(list))throw Error('invalid_response');
      activeBooking=list.length>0;agendaReady=true;
      agenda.replaceChildren();
      if(!list.length)agenda.append(node('p','لا توجد مواعيد نشطة.','muted'));
      for(const row of list){
        const item=card(displayDate(row.starts_at),[row.service,row.counterpart,row.branch].filter(Boolean).join(' · '));
        const status=row.status==='confirmed'?'موعد مؤكد':'قيد الانتظار';
        item.append(node('span',status,'slot-status'));
        if(customer) item.append(button('إلغاء الموعد',async()=>{
          if(busy)return;
          const delta=Date.parse(row.starts_at)-Date.now();
          let late=delta>=0 && delta<=90*60000;
          const warning='بقي على موعدك ٩٠ دقيقة أو أقل. ستُخصم نقطة إذا كان لديك رصيد. هل تؤكد الإلغاء؟';
          if(!confirm(late?warning:'هل تريد إلغاء الموعد؟'))return;
          busy=true;renderDirectory();
          try {
            try{await rpc('mobile_cancel',{booking:row.id,acknowledge_late:late});}
            catch(e){
              if(e.message!=='late_confirmation')throw e;
              if(!confirm(warning))return;
              await rpc('mobile_cancel',{booking:row.id,acknowledge_late:true});
            }
            say('تم إلغاء الموعد');
          }catch(e){say(errorMessage(e));}
          finally{await Promise.all([refreshAgenda(),refreshTimes()]);busy=false;renderDirectory();}
        },'cancel-booking'));
        if(!customer && Date.parse(row.starts_at)<=Date.now()) item.append(button('إتمام الحلاقة والفاتورة',()=>completeVisit(db,row.id,refreshAgenda),'primary'));
        agenda.append(item);
      }
    }catch(e){if(request===agendaRequest)agenda.textContent='تعذر تحميل المواعيد. تحقق من اتصالك واضغط تحديث المواعيد.';}
    finally{if(request===agendaRequest)renderDirectory();}
  }
  async function refreshTimes(){
    const request=++timesRequest;
    timesReady=false;count.textContent='';showAlert();
    directory.textContent='جارٍ تحميل الأوقات…';
    try{
      const list=await rpc('customer_offer_slots',{salon:selectedSalon,branch_id:selectedBranch});
      if(request!==timesRequest)return;
      if(!Array.isArray(list))throw Error('invalid_response');
      rows=list.filter(r=>Date.parse(r.starts_at)>Date.now());
      setOptions(city,'كل المدن',rows.map(r=>r.city));
      setOptions(service,'كل الخدمات',rows.map(r=>r.service));
      timesReady=true;renderDirectory();showAlert();
    }catch(e){if(request===timesRequest)directory.textContent='تعذر تحميل الأوقات. تحقق من الاتصال ثم اضغط تحديث الأوقات.';}
  }
  scheduleActions.append(button('تحديث المواعيد',customer?()=>Promise.all([refreshAgenda(),refreshTimes()]):refreshAgenda));
  if(customer){
    setOptions(city,'كل المدن',[]);setOptions(service,'كل الخدمات',[]);
    search.oninput=renderDirectory;city.onchange=renderDirectory;service.onchange=renderDirectory;offerFilter.onchange=renderDirectory;
    discoverActions.append(filters,bookingState,button('مواعيدي',()=>go('schedule')),button('تحديث الأوقات',()=>Promise.all([refreshAgenda(),refreshTimes()])),count);
    if(typeof window!=='undefined')window.addEventListener('walkin-change',()=>void refreshAgenda());
    await Promise.all([refreshTimes(),refreshAgenda(),setupPreference()]);
    return;
  }
  await refreshAgenda();
  if(typeof window!=='undefined')window.addEventListener('walkin-change',()=>void refreshAgenda());
  if(typeof window!=='undefined'&&!customer)setInterval(()=>{if(!document.hidden&&!document.querySelector('dialog[open]'))void refreshAgenda()},12000);
  const form=document.querySelector('#offerForm'), select=form.elements.service, start=form.elements.start;
  const submit=form.querySelector('button');
  const feedback=node('p','','muted');feedback.setAttribute('aria-live','polite');form.append(feedback);
  const local=value=>new Date(value.getTime()-value.getTimezoneOffset()*60000).toISOString().slice(0,16);
  const setBounds=()=>{start.min=local(new Date(Date.now()+60000));start.max=local(new Date(Date.now()+72*3600000));};
  form.hidden=false;
  async function refreshServices(){
    submit.disabled=true;feedback.textContent='جارٍ تحميل الخدمات…';
    try{
      const list=await rpc('mobile_barber_services');
      if(!Array.isArray(list))throw Error('invalid_response');
      select.replaceChildren(new Option('اختر الخدمة',''),...list.map(r=>new Option(r.label,r.id)));
      feedback.textContent=list.length?'':'اطلب من المدير ربطك بفرع لديه خدمات منشورة.';
      submit.disabled=!list.length;
    }catch{feedback.textContent='تعذر تحميل الخدمات. اضغط تحديث الخدمات.';}
  }
  scheduleActions.append(button('تحديث الخدمات',refreshServices));setBounds();
  start.addEventListener('focus',setBounds);await refreshServices();
  form.onsubmit=async e=>{
    e.preventDefault();if(submit.disabled)return;
    const at=new Date(start.value);
    if(!select.value||!Number.isFinite(at.getTime())||at.getTime()<=Date.now()||at.getTime()>Date.now()+72*3600000){feedback.textContent=errors.invalid_offer;return;}
    submit.disabled=true;
    try{await rpc('mobile_offer',{service:select.value,at_time:at.toISOString()});feedback.textContent='تم نشر الموعد';say('تم نشر الموعد');form.reset();setBounds();}
    catch(e){feedback.textContent=errorMessage(e);}
    finally{submit.disabled=false;}
  };
}

