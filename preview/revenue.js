const el=(tag,text,cls)=>{const e=document.createElement(tag);if(text!=null)e.textContent=text;if(cls)e.className=cls;return e};
const button=(text,fn,cls)=>{const b=el('button',text,cls);b.type='button';b.onclick=fn;return b};
const channels={google_play:['Google Play Billing','اشتراكات وميزات رقمية وإعلانات مدفوعة داخل نسخة Google Play.'],apple_store:['Apple StoreKit','اشتراكات ومشتريات رقمية داخل نسخة iOS.'],galaxy_store:['Samsung Galaxy Store','مشتريات رقمية عبر نظام Samsung IAP بعد قبول صفة البائع.'],admob:['Google AdMob','عائدات الإعلانات في التطبيق؛ مستقلة عن اشتراكات المستخدمين.'],adsense:['Google AdSense','عائدات إعلانات الويب فقط، بعد اعتماد الموقع.'],web_gateway:['بوابة دفع الويب','للويب المستقل فقط بعد قبول التاجر قانونيًا؛ لا تُستخدم لتجاوز فوترة التطبيقات.']};
const states={not_started:'لم يبدأ',in_progress:'قيد الإعداد',ready_for_review:'جاهز للتحقق الخارجي'};
const categories={subscription:'الاشتراكات والفروع',salon_ad:'إعلانات الصالونات',barber_ad:'ترويج الحلاقين',supplier_ad:'إعلانات متاجر الأدوات',ad_network:'شبكات الإعلانات',other:'إيرادات أخرى'};
const type=k=>k==='individual'?'فردي':'شركة',name=e=>e?(e.legal_name||'الاسم القانوني غير مدخل')+' · '+type(e.kind):'غير محدد';
const money=(n,c)=>new Intl.NumberFormat('ar',{maximumFractionDigits:4}).format(Number(n))+' '+c;
const date=v=>v?new Date(v).toLocaleDateString('ar'):'—';
const message=e=>({invalid_profile:'تحقق من الاسم القانوني ورموز الدولة والعملة.',profile_locked:'هذا المستفيد مرتبط بتاريخ مالي. أنشئ ملفًا جديدًا بدل تعديله.',channel_locked:'لا يمكن تعديل قناة مؤكدة من هذه الواجهة.',not_authorized:'يتطلب هذا القسم الإدارة العليا والتحقق الثنائي.'}[e.message]||'تعذر حفظ الإعداد، تحقق من الاتصال والصلاحية.');
function field(label,control){const l=el('label',label);l.append(control);return l}
function choice(options,val){const s=el('select');for(const [v,t] of options)s.append(new Option(t,v));s.value=val;return s}
function input(value,opts={}){const i=el('input');i.value=value||'';Object.assign(i,opts);return i}
function table(head,rows){const wrap=el('div',null,'table-wrap'),t=el('table'),h=el('thead'),tr=el('tr'),b=el('tbody');for(const v of head)tr.append(el('th',v));h.append(tr);for(const row of rows){const r=el('tr');for(const v of row)r.append(el('td',String(v??'—')));b.append(r)}t.append(h,b);wrap.append(t);return wrap}
export async function mountRevenue(db,root){
 let data,chosen=null,busy=false,sequence=0;
 const request=async(action,payload={})=>{const {data,error}=await db.rpc('revenue_manage',{action,payload});if(error)throw error;return data};
 const status=el('p','','revenue-feedback');status.setAttribute('role','status');
 const body=el('div');root.append(el('div','إدارة مصادر دخل المنصة، مستقلة عن حسابات الصالونات والفواتير والهدايا.','notice'),status,body);
 const fail=e=>{status.textContent=message(e)};
 async function load(keep=false){const n=++sequence;status.textContent='جارٍ تحميل الملف المالي…';try{const d=await request('settings');if(n!==sequence)return;if(!Array.isArray(d?.entities)||!Array.isArray(d?.accounts))throw Error('invalid_response');data=d;if(!keep||!d.entities.some(e=>e.id===chosen))chosen=d.planned_entity;draw();status.textContent=''}catch(e){if(n===sequence)fail(e)}}
 async function save(action,payload,after){if(busy)return;busy=true;status.textContent='جارٍ الحفظ…';try{const result=await request(action,payload);if(after)after(result);await load(true);status.textContent='تم حفظ الإعداد التخطيطي. لم يتم تفعيل التحصيل.'}catch(e){fail(e)}finally{busy=false}}
 function edit(entity=null){
  const modal=el('dialog',null,'revenue-editor'),form=el('form'),title=el('h2',entity?'تعديل ملف المستفيد':'إضافة ملف مستفيد جديد');
  const k=choice([['individual','فردي'],['company','شركة']],entity?.kind||'company');k.disabled=!!entity;
  const nm=input(entity?.legal_name,{maxLength:180,placeholder:'كما يظهر في الوثائق البنكية والقانونية'}),c=input(entity?.country||'TR',{maxLength:2,minLength:2,required:true,dir:'ltr'}),cur=input(entity?.reporting_currency||'TRY',{maxLength:3,minLength:3,required:true,dir:'ltr'});
  const feedback=el('p','','revenue-feedback');feedback.setAttribute('role','status');const submit=el('button','حفظ الملف','primary');submit.type='submit';const cancel=button('رجوع',()=>modal.close());form.append(field('نوع المستفيد',k),field('الاسم القانوني (يمكن استكماله لاحقًا)',nm),field('رمز الدولة من حرفين',c),field('عملة التقارير المرجعية',cur),el('p','لا تُدخل رقم الحساب المصرفي أو بيانات الهوية أو كلمات المرور هنا. يتم التحقق منها لدى مزود الدفع.','muted'),feedback,submit,cancel);
  form.onsubmit=async e=>{e.preventDefault();if(busy)return;busy=true;submit.disabled=cancel.disabled=true;try{const result=await request('save_entity',{id:entity?.id||null,kind:k.value,legal_name:nm.value.trim(),country:c.value.trim().toUpperCase(),reporting_currency:cur.value.trim().toUpperCase()});chosen=result.id;modal.close();await load(true);status.textContent='تم حفظ ملف المستفيد. لم يتم تفعيل التحصيل.'}catch(err){feedback.textContent=message(err)}finally{busy=false;submit.disabled=cancel.disabled=false}};
  modal.append(title,form);modal.addEventListener('close',()=>modal.remove());document.body.append(modal);modal.showModal();
 }
 function draw(){
  body.replaceChildren();const chosenEntity=data.entities.find(e=>e.id===chosen),planned=data.entities.find(e=>e.id===data.planned_entity);
  const top=el('section',null,'card revenue-panel');top.append(el('h2','هوية المستفيد المالي'),el('p','المستفيد المخطط: '+name(planned)),el('p','هذه الهوية مستقلة عن ملكية التطبيق وحسابات أصحاب الصالونات. اختيارها لا ينقل الأموال ولا يغيّر القنوات المتصلة.','muted'));
  const controls=el('div',null,'revenue-controls'),sel=choice(data.entities.map(e=>[e.id,name(e)]),chosen);sel.setAttribute('aria-label','ملف المستفيد');sel.onchange=()=>{chosen=sel.value;draw()};controls.append(sel,button('إضافة ملف شركة / فرد',()=>edit()),button('تعديل الملف',()=>edit(chosenEntity)));controls.lastChild.disabled=!chosenEntity||chosenEntity.locked;
  const select=button('اعتماد هذا الملف للتخطيط',()=>{if(confirm('تغيير الملف المخطط فقط؟ لا تُنقل القنوات أو الإيرادات السابقة.'))void save('select_entity',{id:chosen})},'primary');select.disabled=chosen===data.planned_entity;controls.append(select);top.append(controls);if(chosenEntity)top.append(el('p',chosenEntity.country+' · '+chosenEntity.reporting_currency+(chosenEntity.locked?' · ملف مقفل للحفاظ على السجل المالي':''),'muted'));body.append(top);
  const section=el('section',null,'revenue-panel');section.append(el('h2','قنوات الإيرادات'),el('p','حالة الإعداد ليست موافقة من المزود. لا تُفعّل أي قناة من هذه الصفحة.','muted'));const grid=el('div',null,'revenue-channel-grid');
  for(const a of data.accounts.filter(x=>x.entity_id===chosen)){
   const info=channels[a.channel]||[a.channel,''],c=el('article',null,'card revenue-channel');c.append(el('h3',info[0]),el('p',info[1],'muted'));
   if(a.connected_at){c.append(el('strong',a.retired_at?'حساب سابق — السجل محفوظ':'موثق لدى طبقة الربط'),el('small','تاريخ الربط: '+date(a.connected_at),'muted'))}
   else{c.append(el('strong','غير متصل','revenue-unconnected'));const s=choice(Object.entries(states),a.setup_state);s.setAttribute('aria-label','إعداد '+info[0]);const b=button('حفظ مرحلة الإعداد',()=>void save('setup_state',{id:a.id,state:s.value}));c.append(s,b)}
   grid.append(c);
  }
  section.append(grid);body.append(section);
  const models=el('section',null,'card revenue-panel');models.append(el('h2','مصادر الدخل المخطط لها'),el('p',Object.values(categories).join(' · ')),el('p','لا تدخل فواتير خدمات الحلاقة أو هدايا الولاء ضمن إيرادات المنصة. الأسعار والتجارب في الأقسام الأخرى ليست تحصيلًا.','muted'));body.append(models);
  const reports=el('section',null,'card revenue-panel');reports.append(el('h2','تقارير الإيرادات الموثقة'),el('p','الإيراد الصافي في تقرير المزود = الإجمالي − الرسوم − الضرائب المقتطعة − المبالغ المستردة. ليس رصيد البنك أو صافي الربح بعد جميع نفقاتك. لا تُدمج العملات المختلفة.','muted'));
  const rows=data.totals.filter(x=>x.entity_id===chosen);
  if(rows.length)reports.append(table(['القناة','الدخل','العملة','الإجمالي','الرسوم','الضرائب','المسترد','الصافي'],rows.map(x=>[channels[x.channel]?.[0],categories[x.category],x.currency,money(x.gross,x.currency),money(x.fees,x.currency),money(x.taxes,x.currency),money(x.refunds,x.currency),money(x.net,x.currency)])));
  else reports.append(el('p','لا توجد تقارير مالية موثقة مستوردة لهذا المستفيد.','revenue-empty'));
  const recent=data.recent.filter(x=>x.entity_id===chosen);if(recent.length){reports.append(el('h3','آخر الكشوف'),table(['القناة','الفئة','الفترة','الصافي'],recent.map(x=>[channels[x.channel]?.[0],categories[x.category],x.period_start+' — '+x.period_end,money(x.net,x.currency)])))}
  body.append(reports);
  const orders=el('section',null,'card revenue-panel');orders.append(el('h2','طلبات دفع الويب'),el('p',data.gateway_enabled?'إعداد بوابة الويب مفعّل؛ تحقق من المزود.':'بوابة الويب معطّلة — لا يُحصّل المال.','muted'),el('p','هذه الطلبات لا تُضاف إلى إجمالي الكشوف لتجنّب احتساب الإيرادات مرتين.','muted'));
  const list=data.orders.filter(x=>x.entity_id===chosen);if(list.length)orders.append(table(['النوع','المبلغ','الحالة','التاريخ'],list.map(x=>[x.kind==='banner'?'إعلان':'اشتراك',money(x.amount_minor/100,x.currency),({pending:'بانتظار الدفع',paid:'مدفوع',paid_review:'مراجعة',refunded:'مسترد'}[x.status]||x.status),date(x.created_at)])));else orders.append(el('p','لا توجد طلبات دفع مرتبطة بهذا المستفيد.'));
  body.append(orders);
 }
 await load();
}
