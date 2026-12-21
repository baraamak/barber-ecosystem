const kinds={salon_ranking:'ترتيب الصالون الممول',salon_hiring:'توظيف الصالونات',barber_job:'بحث الحلاق عن عمل',supplier_subscription:'اشتراك متجر الأدوات',salon_banner:'إعلانات الصالونات',barber_banner:'إعلانات الحلاقين',supplier_banner:'إعلانات المتاجر'};
const el=(tag,text,cls)=>{const e=document.createElement(tag);if(text!=null)e.textContent=text;if(cls)e.className=cls;return e};
const button=(label,action,cls)=>{const b=el('button',label,cls);b.type='button';b.onclick=action;return b};
const cash=(amount,currency)=>amount==null?'لم يحدد':Number(amount).toLocaleString('ar',{maximumFractionDigits:2})+' '+currency;
const days=n=>Number(n)===30?'30 يوماً':Number(n)===365?'365 يوماً':n+' يوم';
const rpc=async(db,name,args)=>{const {data,error}=await db.rpc(name,args);if(error)throw new Error(error.message);return data};
const grid=()=>el('div',null,'pricing-grid');
function card(title,subtitle){const c=el('article',null,'card pricing-card');if(subtitle)c.append(el('small',subtitle,'muted'));c.append(el('h3',title));return c}
function input(name,caption,value,type='text',opts={}){
 const l=el('label',caption),i=el(type==='select'?'select':type==='textarea'?'textarea':'input');i.name=name;
 if(type==='select')for(const [key,label] of opts.choices)i.append(new Option(label,key));
 else if(type==='textarea')Object.assign(i,opts);else {i.type=type;Object.assign(i,opts);}
 if(type==='checkbox'){i.checked=!!value;l.className='pricing-toggle'}else i.value=value??'';
 l.append(i);return l;
}
function values(form){return Object.fromEntries([...form.elements].filter(i=>i.name).map(i=>[i.name,i.type==='checkbox'?i.checked:i.value]))}
const inputMoney={min:0,max:1000000,step:'.01'};
const trialOptions={required:true,min:0,max:365,step:1};
function viewPackage(p){const c=card(p.name,kinds[p.kind]);if(p.offer_price!=null){const old=el('s',cash(p.price,p.currency),'muted');c.append(old,el('strong',cash(p.offer_price,p.currency),'pricing-price'),el('small','العرض حتى '+p.offer_end+' (UTC)','pricing-offer'))}else c.append(el('strong',cash(p.price,p.currency),'pricing-price'));c.append(el('small','مدة الباقة: '+days(p.duration_days),'muted'));if(p.description)c.append(el('p',p.description));if(p.trial_days)c.append(el('small','تجربة مقترحة: '+days(p.trial_days),'pricing-offer'));return c}
function viewPlan(p){const c=card(p.name,'اشتراك صالون');c.append(el('strong',cash(p.monthly_price,p.currency)+' / شهر','pricing-price'),el('p','كل فرع إضافي: '+cash(p.additional_branch,p.currency)+' شهرياً','muted'));if(p.description)c.append(el('p',p.description));if(p.trial_days)c.append(el('small','تجربة مقترحة: '+days(p.trial_days),'pricing-offer'));return c}
export function mountPricingCatalog(db,root){
 let generation=0;
 async function refresh(){const n=++generation;root.replaceChildren(el('p','جارٍ تحميل الباقات…','muted'));try{
  const d=await rpc(db,'pricing_catalog');if(n!==generation)return;
  root.replaceChildren(el('h1','الباقات والأسعار'),el('div',d.preview_visible?'هذه معاينة للأسعار والباقات المقترحة. لا يمكنك الشراء أو تفعيل إعلان من هذه الصفحة.':'نحن في مرحلة الإطلاق التجريبي. لم تُطرح الباقات المدفوعة بعد.','notice'));
  const cards=grid();for(const p of d.plans||[])cards.append(viewPlan(p));for(const p of d.packages||[])cards.append(viewPackage(p));root.append(cards);
  if(!cards.childElementCount&&d.preview_visible)root.append(el('p','لم تُنشر باقات لهذا الحساب بعد.','muted'));
  root.append(button('تحديث',()=>void refresh()));
 }catch{if(n===generation)root.replaceChildren(el('p','تعذر تحميل الباقات.','notice'),button('إعادة المحاولة',()=>void refresh()))}}
 return refresh;
}
export async function mountPricingAdmin(db,root,{plans,banners}){
 const status=el('p',null,'pricing-feedback');status.setAttribute('role','status');
 const body=el('div'),editor=el('div');root.replaceChildren(status,editor,body);
 let data,busy=false;
 const request=(action,payload={})=>rpc(db,'pricing_manage',{action,payload});
 async function load(){data=await request('settings');draw()}
 async function save(action,payload){if(busy)return;busy=true;status.textContent='جارٍ الحفظ…';try{await request(action,payload);editor.replaceChildren();await load();status.textContent='تم حفظ إعداد الكتالوج. لم يتم تفعيل الدفع.'}catch(e){status.textContent='تعذر الحفظ. تحقق من السعر والتواريخ والصلاحية.'}finally{busy=false}}
 function edit(title,fields,action,extra={}){
  const c=card(title),f=el('form',null,'pricing-form');
  f.append(...fields);const a=el('div',null,'pricing-actions'),submit=el('button','حفظ','primary');submit.type='submit';a.append(submit,button('إلغاء',()=>editor.replaceChildren()));f.append(a);
  f.onsubmit=e=>{e.preventDefault();const v=values(f);if(v.offer_price!==undefined){
    const a=[v.offer_price,v.offer_start,v.offer_end];if(a.some(x=>x!=='')&&(!a.every(x=>x!=='')||v.price===''||Number(v.offer_price)>=Number(v.price)||v.offer_start>v.offer_end)){status.textContent='يجب تحديد سعر عرض أقل من السعر العادي وتاريخي بداية ونهاية صحيحين.';return;}
    if(v.visible&&v.price===''){status.textContent='حدد السعر قبل إظهار الباقة.';return;}
   }void save(action,{...extra,...v});};
  c.append(f);editor.replaceChildren(c);editor.scrollIntoView({block:'nearest'});
 }
 function editPackage(p={}){
  edit(p.id?'تعديل الباقة':'إنشاء باقة',[
   input('kind','نوع الباقة',p.kind||'salon_ranking','select',{choices:Object.entries(kinds)}),
   input('name','اسم الباقة',p.name,'text',{required:true,minLength:2,maxLength:100}),
   input('description','التفاصيل',p.description,'textarea',{maxLength:500}),
   input('currency','العملة',p.currency||'TRY','text',{required:true,pattern:'[A-Za-z]{3}',maxLength:3,minLength:3}),
   input('price','السعر العادي (فارغ للمسودة؛ صفر للمجاني)',p.price,'number',inputMoney),
   input('duration_days','مدة الباقة بالأيام',p.duration_days||7,'number',{required:true,min:1,max:365,step:1}),
   input('trial_days','أيام التجربة المقترحة (اختياري؛ صفر بلا تجربة)',p.trial_days||0,'number',trialOptions),
   input('offer_price','سعر العرض (اختياري)',p.offer_price,'number',inputMoney),
   input('offer_start','بداية العرض (UTC)',p.offer_start,'date'),
   input('offer_end','نهاية العرض (UTC)',p.offer_end,'date'),
   input('visible','إظهار الباقة في المعاينة عند فتح الكتالوج',p.visible,'checkbox')
  ],'save_package',{id:p.id||null});
 }
 function editPlan(p){
  edit('إعداد عرض خطة الصالون',[
   input('description','وصف الخطة',p.catalog_description,'textarea',{maxLength:500}),
   input('trial_days','أيام التجربة المقترحة (لا تُفعّل تلقائياً)',p.suggested_trial_days,'number',trialOptions),
   input('visible','إظهار الخطة في المعاينة إذا كانت متاحة',p.catalog_visible,'checkbox')
  ],'plan_details',{id:p.id});
 }
 function draw(){
  body.replaceChildren();
  const intro=card('مرحلة الإطلاق'),state=el('strong',data.preview_visible?'معاينة الأسعار مفتوحة':'الكتالوج مغلق · إطلاق تجريبي','pricing-price');
  intro.append(state,el('p','التحكم بالعرض فقط. لا يغيّر هذا الإعداد صلاحيات المستخدمين أو تفعيل بوابة الدفع. '+(data.gateway_enabled?'بوابة الويب مفعّلة بشكل مستقل.':'بوابة الدفع غير متصلة.'),'muted'),button(data.preview_visible?'إخفاء معاينة الأسعار':'إظهار معاينة الأسعار',()=>{if(confirm(data.preview_visible?'إخفاء كل الباقات من واجهات المستخدمين؟':'عرض الباقات المحددة فقط، دون شراء أو تحصيل؟'))void save('set_preview',{visible:!data.preview_visible})},'primary'));
  body.append(intro);
  const planHeader=el('div',null,'pricing-actions');planHeader.append(el('h2','اشتراكات الصالونات والفروع'),button('إدارة الخطط والأسعار',plans));body.append(planHeader,el('p','الأسعار الشهرية والفروع الإضافية من جدول خطط الاشتراك الحالي؛ يتم تعيين التجارب الفعلية من قسم المؤسسات.','muted'));
  const pg=grid();for(const p of data.plans||[]){const c=viewPlan({...p,description:p.catalog_description,trial_days:p.suggested_trial_days});c.append(el('small',p.active&&p.catalog_visible?'محدد للمعاينة':'غير ظاهر','muted'),button('إعداد العرض والتجربة',()=>editPlan(p)));pg.append(c)}if(!pg.childElementCount)pg.append(el('p','أنشئ خطة اشتراك لتحديد سعر الصالون والفرع الإضافي.','muted'));body.append(pg);
  const h=el('div',null,'pricing-actions');h.append(el('h2','باقات الترويج والمتاجر'),button('باقة جديدة',()=>editPackage(),'primary'));body.append(h,el('p','مسودات باقات لا تُنشئ اشتراكاً أو إعلاناً. عروض الأسعار هنا ليست عروض دفع مؤكدة.','muted'));
  const cards=grid();for(const p of data.packages||[]){const c=card(p.name,kinds[p.kind]);c.append(el('strong',cash(p.price,p.currency),'pricing-price'),el('small','المدة: '+days(p.duration_days)+(p.trial_days?' · تجربة: '+days(p.trial_days):''),'muted'),el('small',p.visible?'محدد للمعاينة':'مسودة مخفية','pricing-offer'));if(p.offer_price!=null)c.append(el('p','عرض '+cash(p.offer_price,p.currency)+' · '+p.offer_start+' — '+p.offer_end,'muted'));c.append(button('تعديل الباقة',()=>editPackage(p)));cards.append(c);}body.append(cards);
  const ad=card('سعر المساحات الإعلانية الحالية');ad.append(el('p','تحديد سعر اليوم لكل جمهور، بما فيه الكاشير والتابلت، يتم من سياسة المساحات.','muted'),button('إدارة المساحات الإعلانية',banners));body.append(ad)
 }
 await load();
}
