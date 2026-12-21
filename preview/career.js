import {readImage,safeImage} from './commerce.js?v=023';
const el=(tag,text,cls)=>{const n=document.createElement(tag);if(text!=null)n.textContent=text;if(cls)n.className=cls;return n};
const add=(p,...xs)=>{p.append(...xs);return p};
const card=(title,...xs)=>add(el('article',null,'card hiring-card'),el('h2',title),...xs);
const label=(t,x)=>add(el('label',t),x);
const input=(name,v='',props={})=>{const e=el('input');e.name=name;e.value=v??'';Object.assign(e,props);return e};
const area=(name,v='',max=1000)=>{const e=el('textarea');e.name=name;e.value=v??'';e.maxLength=max;e.rows=3;return e};
const select=(name,opts,v)=>{const e=el('select');e.name=name;for(const [k,t] of opts)e.append(new Option(t,k));e.value=v??opts[0]?.[0];return e};
const btn=(txt,run,cls)=>{const b=el('button',txt,cls);b.type='button';b.onclick=async()=>{if(b.disabled)return;b.disabled=true;try{await run()}finally{b.disabled=false}};return b};
const date=v=>v?new Date(v).toLocaleString('ar',{dateStyle:'medium',timeStyle:'short'}):'—';
const geo=x=>['country','province','city','district'].map(k=>x?.[k]).filter(Boolean).join(' · ');
const statuses={pending:'بانتظار الموافقة',accepted:'مقعد مؤكد',declined:'مرفوض',withdrawn:'منسحب'};
const formats={full_time:'دوام كامل',part_time:'دوام جزئي',flexible:'مرن',any:'أي نوع دوام'};
const errors={not_authorized:'لا تملك صلاحية هذه العملية.',invalid_locations:'تحقق من ترتيب الدولة والمحافظة والمدينة والحي.',save_profile_first:'احفظ السيرة المهنية أولاً.',photo_limit:'يمكن إضافة 8 صور كحد أقصى.',invalid_photo:'اختر صورة صحيحة بحجم مناسب.',image:'اختر صورة JPEG أو PNG أو WebP مناسبة.',invalid_branch:'حدد موقع الفرع في قسم شواغر صالوناتي أولاً.',invalid_course:'تحقق من التواريخ وعدد المقاعد.',course_limit:'بلغ الفرع حد الدورات القادمة.',course_full:'الدورة ممتلئة أو لم تعد متاحة.',seats_below_accepted:'لا يمكن تقليل المقاعد إلى أقل من عدد المقبولين.',course_has_participants:'هناك مشاركون مقبولون؛ لا يمكن تغيير موعد الدورة أو سعرها أو عنوانها.',course_started:'بدأت الدورة ولا يمكن تغيير الطلب.',already_contacted:'تم إرسال طلب سابق لهذه الدورة.',invalid_compensation:'تحقق من العملة والحد الأدنى والأعلى ونسبة العمولة.',interest_limit:'بلغت حد الطلبات اليومية.',not_found:'لم يعد هذا العنصر متاحاً.'};
const msg=e=>errors[e?.message]||'تعذر تنفيذ العملية. تحقق من البيانات والاتصال.';
async function rpc(db,action,payload={}){const {data,error}=await db.rpc('career',{action,payload});if(error)throw Error(error.message);return data}
const localTime=v=>{if(!v)return '';const d=new Date(v);return new Date(d.getTime()-d.getTimezoneOffset()*60000).toISOString().slice(0,16)};
const number=v=>Number(v).toLocaleString('ar');
function form(title,fields,save,status,button='حفظ'){const f=el('form',null,'hiring-form'),b=el('button',button,'primary');b.type='submit';f.append(...fields,b);f.onsubmit=async e=>{e.preventDefault();b.disabled=true;status.textContent='جارٍ الحفظ…';try{await save(f);status.textContent='تم الحفظ بنجاح.'}catch(e){status.textContent=msg(e)}finally{b.disabled=false}};return card(title,f)}
export function compensationText(x){
 if(!x||x.mode==='negotiable')return 'الأجر حسب الاتفاق';
 const range=x.min==null?'':number(x.min)+(Number(x.max)!==Number(x.min)?' – '+number(x.max):'')+' '+x.currency+' / '+({month:'شهر',week:'أسبوع',day:'يوم'}[x.period]||'');
 const cm=x.commission==null?'':'عمولة '+number(x.commission)+'%';
 return [x.mode==='fixed'||x.mode==='mixed'?range:'',x.mode==='commission'||x.mode==='mixed'?cm:''].filter(Boolean).join(' + ')||'الأجر حسب الاتفاق';
}
export function compensationEditor(value={},barber=false){
 const mode=select('compensation_mode',[['negotiable','حسب الاتفاق'],['fixed','راتب ثابت'],['commission','عمولة فقط'],['mixed','راتب + عمولة']],value.mode||'negotiable');
 const min=input('salary_min',value.min??'',{type:'number',min:0,max:1000000000,step:.01});
 const max=input('salary_max',value.max??'',{type:'number',min:0,max:1000000000,step:.01});
 const currency=input('salary_currency',value.currency||'TRY',{maxLength:3,minLength:3,pattern:'[A-Za-z]{3}'});
 const period=select('salary_period',[['month','شهري'],['week','أسبوعي'],['day','يومي']],value.period||'month');
 const commission=input('salary_commission',value.commission??'',{type:'number',min:0,max:100,step:.01});
 const money=add(el('div',null,'career-salary-grid'),label('الحد الأدنى',min),label('الحد الأعلى (اختياري)',max),label('العملة (مثل TRY أو EUR)',currency),label('الفترة',period)),comm=label('نسبة العمولة من الخدمة (%)',commission);
 const box=add(el('div',null,'career-editor'),el('h3',barber?'الأجر المطلوب':'الأجر المعروض'),label('نظام الأجر',mode),money,comm,el('small','الأرقام للتفاوض في الإعلان فقط؛ لا تغيّر نظام رواتب الصالون أو الفوترة.','muted'));
 function reflect(){const fixed=['fixed','mixed'].includes(mode.value),pct=['commission','mixed'].includes(mode.value);money.hidden=!fixed;comm.hidden=!pct;for(const x of [min,max,currency,period]){x.disabled=!fixed}min.required=fixed;currency.required=fixed;commission.disabled=!pct;commission.required=pct}mode.onchange=reflect;reflect();
 return {box,read:()=>({mode:mode.value,...(['fixed','mixed'].includes(mode.value)?{min:Number(min.value),max:max.value===''?null:Number(max.value),currency:currency.value.toUpperCase(),period:period.value}:{}),...(['commission','mixed'].includes(mode.value)?{commission:Number(commission.value)}:{})})};
}
function portfolioView(d,{editable=false,onDelete}={}){
 const out=el('div',null,'career-portfolio');if(!d?.profile){out.append(el('p','لم يشارك الحلاق ملفاً مهنياً بعد.','muted'));return out}
 const p=d.profile;out.append(el('h3',p.headline||'الملف المهني'));for(const [k,t] of [['skills','المهارات'],['languages','اللغات'],['work_history','الخبرات السابقة'],['certificates','الشهادات والدورات']])if(p[k])out.append(el('strong',t),el('p',p[k],'career-preline'));
 out.append(el('small','هذه المعلومات المهنية يقدمها الحلاق بنفسه وليست شهادات موثّقة من المنصة.','muted'));
 const grid=el('div',null,'career-gallery');for(const f of d.photos||[]){const img=safeImage(f.image_data);if(!img)continue;img.alt=f.caption||'صورة عمل الحلاق';const piece=add(el('figure'),img,el('figcaption',f.caption||''));if(editable)piece.append(btn('حذف الصورة',()=>onDelete(f.id)));grid.append(piece)}if(grid.children.length)out.append(el('h3','معرض الأعمال'),grid);return out;
}
export function candidatePortfolioButton(db,postId){
 const box=el('div',null,'career-detail'),out=el('div');let shown=false;
 const b=btn('عرض السيرة ومعرض الأعمال',async()=>{if(shown){out.replaceChildren();b.textContent='عرض السيرة ومعرض الأعمال';shown=false;return}out.textContent='جارٍ تحميل الملف…';try{const d=await rpc(db,'candidate_detail',{post:postId});out.replaceChildren(portfolioView(d));shown=true;b.textContent='إخفاء الملف المهني'}catch(e){out.textContent=msg(e)}});
 box.append(b,out);return box;
}
export async function matchingCount(db){try{const v=await rpc(db,'alert_list');return Number(v?.unread||0)}catch{return 0}}
export function mountCareer(db,root,role,mode,helpers={}){
 const barber=role==='barber',main=el('div'),status=el('p',null,'muted');status.setAttribute('role','status');root.append(status,main);let editing=null,offset=0,filter={},generation=0;
 const request=(a,p)=>rpc(db,a,p),{locFields,locationsEditor,suggestions=[],onJob,onAlertsChange}=helpers;
 async function mutate(fn){try{await fn();await load();status.textContent='تم الحفظ بنجاح.'}catch(e){status.textContent=msg(e)}}
 async function load(){const n=++generation;status.textContent='جارٍ التحميل…';try{
 if(mode==='profile'){const d=await request('profile_get');if(n!==generation)return;main.replaceChildren();renderProfile(d)}
 else if(mode==='alerts'){const [p,m]=await Promise.all([request('alert_settings'),request('alert_list')]);if(n!==generation)return;main.replaceChildren();renderAlerts(p,m);onAlertsChange?.(m.unread||0)}
 else {const d=await request('course_settings');if(n!==generation)return;main.replaceChildren();if(barber)await renderCourseSearch(d,n);else renderCourseManager(d)}
 if(n===generation)status.textContent='';
 }catch(e){if(n===generation){main.replaceChildren();status.textContent=msg(e)}}}
 function renderProfile(d){const p=d.profile||{},shared=input('shared','on',{type:'checkbox',checked:p.shared===true,disabled:p.held===true});
 const headline=input('headline',p.headline,{maxLength:120,placeholder:'مثال: حلاق متخصص في القصات الحديثة'}),skills=area('skills',p.skills,800),language=area('languages',p.languages,300),history=area('work_history',p.work_history,1500),certs=area('certificates',p.certificates,1000);
 main.append(el('p','يُعرض الملف فقط لأصحاب الصالونات عبر إعلانك المنشور للبحث عن عمل، عندما تختار مشاركته. لا نعرض البريد أو الهاتف تلقائياً.','muted'),form('السيرة المهنية',[label('المسمى المهني',headline),label('المهارات',skills),label('اللغات',language),label('الخبرات المهنية السابقة',history),label('الشهادات والدورات (معلومات ذاتية)',certs),label(p.held?'المشاركة موقوفة من الإدارة':'السماح بمشاركة السيرة والصور مع أصحاب الصالونات',shared)],async()=>{await request('profile_save',{headline:headline.value,skills:skills.value,languages:language.value,work_history:history.value,certificates:certs.value,shared:shared.checked});await load()},status,'حفظ الملف المهني'));
 if(!d.profile){main.append(card('معرض الأعمال',el('p','احفظ السيرة أولاً لتتمكن من إضافة الصور.','muted')));return}
 const gallery=portfolioView(d,{editable:true,onDelete:id=>{if(confirm('حذف هذه الصورة نهائياً؟'))return mutate(()=>request('photo_delete',{id}))}});
 const c=card('معرض الأعمال · '+d.photos.length+' / 8',gallery);main.append(c);
 if(d.photos.length<8){const file=input('photo','',{type:'file',accept:'image/jpeg,image/png,image/webp',required:true}),caption=input('caption','',{maxLength:140}),permission=input('permission','on',{type:'checkbox',required:true});c.append(form('إضافة صورة عمل',[label('صورة القصّة أو التصميم',file),label('وصف مختصر (اختياري)',caption),label('هذه صورة أملك حق نشرها، وموافقة الشخص الظاهر فيها إن وُجد',permission),el('small','تُضغط الصورة إلى JPEG وتُحذف بياناتها الوصفية في المتصفح.','muted')],async()=>{const jpg=await readImage(file.files[0]);if(!jpg)throw Error('invalid_photo');await request('photo_add',{image_data:jpg,caption:caption.value});await load()},status,'رفع الصورة'))}}
 function renderAlerts(p,m){const enabled=input('enabled','on',{type:'checkbox',checked:p.enabled===true}),locs=locationsEditor(p.locations||[],suggestions),type=select('job_type',Object.entries(formats),p.job_type||'any'),experience=input('experience',p.experience??0,{type:'number',min:0,max:70,step:1,required:true}),search=input('search',p.search||'',{maxLength:120,placeholder:'مثال: حلاق رجالي'});
 const fields=add(el('div',null,'career-editor'),locs.box,label('نوع الدوام',type),label('سنوات خبرتك',experience),label('كلمة مطلوبة (اختياري)',search));
 const reflect=()=>{fields.hidden=!enabled.checked;fields.querySelectorAll('input,select,button,textarea').forEach(x=>x.disabled=!enabled.checked)};enabled.onchange=reflect;reflect();
 main.append(form('تنبيهات الوظائف المناسبة',[label('تفعيل التنبيهات داخل التطبيق',enabled),fields,el('small','تُحسب الوظائف المطابقة عند فتح التطبيق أو تحديث القسم. لا توجد إشعارات هاتف أو رسائل SMS بعد.','muted')],async()=>{await request('alert_save',{enabled:enabled.checked,locations:enabled.checked?locs.read():[],job_type:type.value,experience:Number(experience.value),search:search.value});await load()},status,'حفظ تفضيلات التنبيه'));
 if(!p.enabled)return;
 const list=card('الوظائف المطابقة · '+(m.unread||0)+' جديدة',btn('تحديث الوظائف',load),btn('تعليم الكل كمقروء',()=>mutate(()=>request('alert_seen'))));
 if(!m.matches?.length)list.append(el('p','لا توجد وظائف مطابقة حالياً.','muted'));for(const x of m.matches||[]){const c=card(x.title,el('p',x.shop+' · '+x.branch+' · '+geo(x.location),'muted'),el('p',compensationText(x.compensation)));if(x.unread)c.prepend(el('span','جديد','ad-badge'));c.append(btn('عرض الفرصة',()=>onJob?.(x),'primary'));list.append(c)}main.append(list);
 }
 async function renderCourseSearch(d,n){const loc=locFields(filter,false,suggestions);for(const k of Object.keys(loc.controls))loc.controls[k].required=false;const term=input('search',filter.search||'',{maxLength:120,placeholder:'ابحث عن دورة أو صالون'}),f=el('form',null,'hiring-form'),submit=el('button','بحث عن دورات','primary');submit.type='submit';f.append(loc.box,label('البحث',term),submit);
 f.onsubmit=e=>{e.preventDefault();filter={...loc.read(),search:term.value.trim()};offset=0;void load()};main.append(card('الدورات التدريبية القادمة',el('p','رسوم الدورة إن وجدت هي سعر معلن فقط. إرسال الطلب لا يعني الدفع أو ضمان المقعد.','muted'),f));
 const rows=await request('course_search',{...filter,offset});if(n!==generation)return;
 const list=el('div',null,'hiring-results');if(!rows.length)list.append(card('لا توجد دورات مطابقة'));for(const x of rows){const c=card(x.title,el('p',x.shop+' · '+x.branch+' · '+geo(x.location),'muted'),el('p',date(x.starts_at)+' — '+date(x.ends_at)),el('p',x.description,'career-preline'),el('strong',x.fee>0?number(x.fee)+' '+x.currency+' · السعر المعلن':'دورة مجانية'),el('p','المقاعد المتبقية: '+x.available+' / '+x.seats,'muted'));
 if(x.request_state)c.append(el('p',statuses[x.request_state]||x.request_state,'hiring-star'));else if(x.available>0)c.append(btn('طلب مقعد',()=>{if(c.querySelector('form'))return;const note=area('note','',500);c.append(form('طلب الالتحاق',[label('رسالة للصالون (اختيارية)',note)],async()=>{await request('course_apply',{id:x.id,note:note.value});await load()},status,'إرسال طلب الالتحاق'))},'primary'));list.append(c)}main.append(list);
 const prev=btn('السابق',()=>{offset=Math.max(0,offset-30);return load()}),next=btn('التالي',()=>{offset+=30;return load()});prev.disabled=offset===0;next.disabled=rows.length<30;main.append(add(el('div',null,'hiring-actions'),prev,el('span','صفحة '+(offset/30+1)),next));
 main.append(el('h2','طلباتي للدورات'));for(const x of d.requests||[]){const c=card(x.title,el('p',x.shop+' · '+date(x.starts_at),'muted'),el('p',statuses[x.state]||x.state,'hiring-star'));if(x.held||!x.active)c.append(el('p','أوقف المنظم نشر الدورة؛ تواصل مع الصالون للتأكد من الموعد.','muted'));if(['pending','accepted'].includes(x.state)&&new Date(x.starts_at)>new Date())c.append(btn('سحب الطلب',()=>mutate(()=>request('course_reply',{id:x.id,state:'withdrawn'}))));main.append(c)}
 }
 function renderCourseManager(d){const branches=d.branches||[];if(!branches.length){main.append(card('أضف فرعاً نشطاً أولاً'));return}
 main.append(el('p','انشر دورات تدريبية وحدد الموعد والمقاعد والسعر، ثم وافق على طلبات الحلاقين. لا يجري تحصيل رسوم الدورة من التطبيق حالياً.','muted'));
 const x=editing,branch=select('branch',branches.map(b=>[b.id,b.name]),x?.branch_id),title=input('title',x?.title,{required:true,minLength:2,maxLength:120}),description=area('description',x?.description,1500),start=input('starts_at',localTime(x?.starts_at),{type:'datetime-local',required:true}),end=input('ends_at',localTime(x?.ends_at),{type:'datetime-local',required:true}),seats=input('seats',x?.seats??10,{type:'number',min:1,max:500,step:1,required:true}),fee=input('fee',x?.fee??0,{type:'number',min:0,max:1000000,step:.01,required:true}),currency=input('currency',x?.currency||'TRY',{minLength:3,maxLength:3,pattern:'[A-Za-z]{3}',required:true}),active=input('active','on',{type:'checkbox',checked:x?.active??true});if(x)branch.disabled=true;
 const editor=form(x?'تعديل الدورة':'إعلان دورة تدريبية',[label('الفرع',branch),label('عنوان الدورة',title),label('وصف المحتوى والمدرب',description),label('بداية الدورة (بتوقيت جهازك)',start),label('نهاية الدورة (بتوقيت جهازك)',end),label('عدد المقاعد',seats),label('سعر الدورة (0 = مجانية)',fee),label('رمز العملة',currency),label('نشر الدورة',active)],async()=>{await request('course_save',{id:x?.id||null,branch:branch.value,title:title.value,description:description.value,starts_at:new Date(start.value).toISOString(),ends_at:new Date(end.value).toISOString(),seats:Number(seats.value),fee:Number(fee.value),currency:currency.value.toUpperCase(),active:active.checked});editing=null;await load()},status,'حفظ الدورة');
 if(x)editor.append(btn('إلغاء التعديل',()=>{editing=null;return load()}));main.append(editor,el('h2','دورات فروعك'));
 for(const c of d.courses||[]){const item=card(c.title,el('p',date(c.starts_at)+' · '+(c.fee>0?number(c.fee)+' '+c.currency:'مجانية')),el('p','المقبولون: '+c.accepted+' / '+c.seats),el('p',c.held?'موقوفة من الإدارة':c.active?'منشورة':'غير منشورة','muted'));if(!c.held&&new Date(c.starts_at)>new Date())item.append(btn('تعديل',()=>{editing=c;return load()}));if(c.active)item.append(btn('إيقاف النشر',()=>mutate(()=>request('course_close',{id:c.id}))));main.append(item)}
 main.append(el('h2','طلبات الالتحاق'));for(const r of d.requests||[]){const c=card(r.barber,el('p',r.title+' · '+date(r.starts_at),'muted'),el('p',r.note),el('p',statuses[r.state]||r.state,'hiring-star'));if(r.state==='pending'&&new Date(r.starts_at)>new Date()){if(r.active&&!r.held)c.append(btn('قبول المقعد',()=>mutate(()=>request('course_reply',{id:r.id,state:'accepted'})),'primary'));c.append(btn('رفض الطلب',()=>mutate(()=>request('course_reply',{id:r.id,state:'declined'}))))}main.append(c)}
 }
 return load();
}
export async function renderCareerAdmin(db,root){
 const status=el('p',null,'muted'),main=el('div');root.append(el('h2','الملفات المهنية والدورات التدريبية'),status,main);
 const request=(a,p)=>rpc(db,a,p);
 async function load(){status.textContent='جارٍ التحميل…';try{const d=await request('admin_list');main.replaceChildren();for(const p of d.profiles||[]){const c=card(p.name,el('p',p.headline||'بدون مسمى'),el('p',p.photo_count+' صور · '+(p.held?'موقوف من الإدارة':p.shared?'مشارك':'خاص'),'muted')),detail=el('div');c.append(btn('مراجعة الملف والصور',async()=>{try{detail.replaceChildren(portfolioView(await request('admin_profile',{id:p.id})))}catch(e){detail.textContent=msg(e)}}),detail,btn(p.held?'رفع منع المشاركة':'منع المشاركة',async()=>{try{await request('admin_profile_hold',{id:p.id,held:!p.held});await load()}catch(e){status.textContent=msg(e)}}));main.append(c)}
 for(const x of d.courses||[]){const c=card(x.title,el('p',x.shop+' · '+x.branch+' · '+date(x.starts_at),'muted'),el('p',x.held?'موقوفة':x.active?'منشورة':'غير منشورة'));c.append(btn(x.held?'رفع المنع':'منع نشر الدورة',async()=>{try{await request('admin_course_hold',{id:x.id,held:!x.held});await load()}catch(e){status.textContent=msg(e)}}));main.append(c)}if(!main.children.length)main.append(el('p','لا توجد ملفات مهنية أو دورات بعد.','muted'));status.textContent=''}catch(e){status.textContent=msg(e)}}await load()
}
