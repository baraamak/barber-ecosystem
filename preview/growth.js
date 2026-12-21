import {qrMatrix} from './qr-local.js';
const roles={customer:'زبون',barber:'حلاق',shop_owner:'صاحب صالون',supplier:'متجر',unknown:'لم يستكمل الحساب'};
const states={pending:'بانتظار المراجعة',approved:'دعوة معتمدة',rejected:'غير معتمدة'};
const el=(tag,text,cls)=>{const e=document.createElement(tag);if(text!=null)e.textContent=text;if(cls)e.className=cls;return e};
const button=(text,fn,cls)=>{const b=el('button',text,cls);b.type='button';b.onclick=fn;return b};
const rpc=async(db,name,args={})=>{const {data,error}=await db.rpc(name,args);if(error)throw Error(error.message);return data};
const number=n=>Number(n||0).toLocaleString('ar');
const city=x=>[x.country,x.city].filter(Boolean).join(' · ')||'غير محدد';
const label=(text,input)=>{const l=el('label',text);l.append(input);return l};
const field=(name,value='',type='text')=>{const i=el('input');i.name=name;i.type=type;i.value=value??'';i.maxLength=100;return i};
const metric=(title,value)=>{const c=el('div',null,'growth-metric');c.append(el('small',title),el('strong',number(value)));return c};
const card=(title)=>{const c=el('article',null,'card growth-card');if(title)c.append(el('h2',title));return c};
function referralQR(value){
 const matrix=qrMatrix(value),scale=7,canvas=el('canvas');canvas.width=canvas.height=(matrix.length+8)*scale;
 canvas.setAttribute('aria-label','رمز QR لرابط الدعوة');const ctx=canvas.getContext('2d');ctx.fillStyle='#fff';ctx.fillRect(0,0,canvas.width,canvas.height);ctx.fillStyle='#000';
 matrix.forEach((row,y)=>row.forEach((on,x)=>{if(on)ctx.fillRect((x+4)*scale,(y+4)*scale,scale,scale)}));
 const holder=el('div',null,'growth-qr'),a=el('a','تنزيل رمز الدعوة');a.href=canvas.toDataURL('image/png');a.download='barber-invite-qr.png';a.className='salon-action';holder.append(canvas,a);return holder;
}
export function mountGrowthUser(db,root){
 const status=el('p',null,'growth-feedback');status.setAttribute('role','status');const content=el('div');root.replaceChildren(el('h1','دعوة الأصدقاء'),status,content);let seq=0,busy=false;
 async function request(action='settings',payload={}){return rpc(db,'growth_my',{action,payload})}
 async function refresh(){const n=++seq;content.replaceChildren(el('p','جارٍ تحميل الدعوات…','muted'));try{const d=await request();if(n===seq)draw(d)}catch{if(n===seq)content.replaceChildren(el('p','تعذر تحميل الدعوات.','notice'),button('إعادة المحاولة',()=>void refresh()))}}
 async function save(action,payload={}){if(busy)return;busy=true;status.textContent='جارٍ الحفظ…';try{const d=await request(action,payload);draw(d);status.textContent='تم الحفظ.'}catch{status.textContent='تعذر الحفظ؛ تحقق من اتصالك وإعدادات الدعوات.'}finally{busy=false}}
 function draw(d){
  content.replaceChildren();if(!d.eligible){content.append(el('p','أكد بريدك الإلكتروني لتتمكن من المشاركة.','notice'));return;}
  const metrics=el('div',null,'growth-metrics');metrics.append(metric('تسجيلات عبر رابطك',d.joined),metric('حسابات مؤكدة',d.confirmed),metric('دعوات معتمدة',d.approved));content.append(metrics);
  const intro=card('شارك رابطك الشخصي');intro.append(el('p','ادعُ زبوناً أو حلاقاً أو صالوناً أو متجر أدوات. يُسجل الحساب الجديد عبر رابطك، وتُعتمد الدعوة بعد تأكيد البريد ونشاط فعلي ومراجعة الإدارة.','muted'));
  if(!d.accepting)intro.append(el('p','استقبال الدعوات متوقف الآن. سجل الدعوات السابقة محفوظ.','notice'));
  else if(!d.code)intro.append(button('إنشاء رابط الدعوة',()=>void save('generate'),'primary'));
  else {
   const url=new URL('./auth.html',location.href);url.searchParams.set('ref',d.code);
   const i=field('invite',url.href);i.readOnly=true;i.dir='ltr';i.setAttribute('aria-label','رابط الدعوة الشخصي');
   const a=el('div',null,'growth-actions');a.append(button('نسخ الرابط',async()=>{try{await navigator.clipboard.writeText(url.href);status.textContent='تم نسخ الرابط.'}catch{i.select();status.textContent='حدد الرابط وانسخه يدوياً.'}}));
   if(navigator.share)a.append(button('مشاركة الدعوة',async()=>{try{await navigator.share({title:'Barber Ecosystem',text:'انضم إلى منصة الحلاقة',url:url.href})}catch{}}));
   intro.append(i,a);try{intro.append(referralQR(url.href))}catch{intro.append(el('small','الرابط جاهز للمشاركة؛ تعذر إنشاء QR.','muted'))}
  }
  if(d.invited_state)intro.append(el('small','دعوتك للانضمام: '+states[d.invited_state],'growth-note'));content.append(intro);
  const early=card('المشاركون الأوائل');early.append(el('strong',d.early?'✦ مشارك مبكر':d.early_enabled?'متاح للمراجعة بعد نشاطك الأول':'لم يُفتح برنامج التقدير بعد','growth-note'),el('p','شارة تقدير داخل حسابك، وليست رصيداً نقدياً أو خصماً أو اشتراكاً مدفوعاً.','muted'));content.append(early);
  const locationCard=card('مدينتك (اختياري)'),f=el('form',null,'growth-form'),co=field('country',d.location?.country),ci=field('city',d.location?.city);
  co.placeholder='مثال: Türkiye';ci.placeholder='مثال: Istanbul';co.minLength=ci.minLength=2;
  f.append(label('الدولة',co),label('المدينة',ci));const submit=el('button','حفظ المدينة','primary');submit.type='submit';f.append(submit,button('حذف المدينة',()=>void save('location',{country:'',city:''})));
  f.onsubmit=e=>{e.preventDefault();if(!co.value.trim()||!ci.value.trim()){status.textContent='أدخل الدولة والمدينة معاً أو احذفهما.';return}void save('location',{country:co.value,city:ci.value})};
  locationCard.append(el('p','تساعدنا المدينة التي تختارها على تحسين انتشار المنصة. لا نطلب عنوانك أو موقع هاتفك.','muted'),f);content.append(locationCard,button('تحديث',()=>void refresh()));
 }
 return refresh;
}
export async function mountGrowthAdmin(db,root){
 const status=el('p',null,'growth-feedback'),overview=el('div'),list=el('div'),nav=el('div',null,'growth-actions');status.setAttribute('role','status');root.replaceChildren(status,overview,nav,list);
 const tabs={referrals:'مراجعة الدعوات',candidates:'المشاركون الأوائل',cities:'نمو المدن'};let tab='referrals',offset=0,search='',data,busy=false,seq=0;
 const request=(action='settings',payload={})=>rpc(db,'growth_admin',{action,payload});
 const feedback=e=>status.textContent=e?.message==='activity_required'?'يلزم حساب مؤكد ونشاط فعلي صالح للمراجعة، وأن يكون البرنامج مفتوحاً لمنح الشارة.':'تعذر إتمام العملية؛ تحقق من الاتصال والصلاحيات.';
 for(const [k,t] of Object.entries(tabs)){const b=button(t,()=>{tab=k;offset=0;search='';void drawList()});b.dataset.tab=k;nav.append(b)}
 async function mutate(action,payload){if(busy)return;busy=true;status.textContent='جارٍ الحفظ…';try{await request(action,payload);await refresh();status.textContent='تم الحفظ.'}catch(e){feedback(e)}finally{busy=false}}
 async function refresh(){data=await request();drawOverview();await drawList()}
 function drawOverview(){
  overview.replaceChildren();const metrics=el('div',null,'growth-metrics');
  for(const [title,key] of [['روابط دعوة','codes'],['حسابات عبر الدعوات','joined'],['حسابات مؤكدة','confirmed'],['دعوات معتمدة','approved'],['شارات مبكرة','early'],['حسابات حددت مدينتها','located']])metrics.append(metric(title,data[key]));overview.append(metrics);
  const s=card('إعدادات الاستقطاب'),f=el('form',null,'growth-actions'),accept=field('accepting','','checkbox'),early=field('early_enabled','','checkbox');accept.checked=data.accepting;early.checked=data.early_enabled;
  const l1=label('استقبال دعوات الحسابات الجديدة',accept),l2=label('السماح بمنح شارة المشارك المبكر',early);l1.className=l2.className='growth-check';
  const save=el('button','حفظ إعدادات الاستقطاب','primary');save.type='submit';f.append(l1,l2,save);f.onsubmit=e=>{e.preventDefault();void mutate('configure',{accepting:accept.checked,early_enabled:early.checked})};
  s.append(el('p','الدعوة المعتمدة والشارة للتقدير فقط. لا تُنشئ دفعة أو هدية أو خصماً أو صلاحية اشتراك.','muted'),f);overview.append(s);
 }
 function rowCells(tr,items){for(const value of items){const td=el('td');if(value instanceof Node)td.append(value);else td.textContent=value??'—';tr.append(td)}}
 async function drawList(){
  const n=++seq,k=tab;nav.querySelectorAll('button').forEach(b=>b.classList.toggle('primary',b.dataset.tab===k));list.replaceChildren(el('p','جارٍ تحميل البيانات…','muted'));
  try{const rows=await request(k,{offset,search});if(n!==seq)return;list.replaceChildren();
   const form=el('form',null,'growth-actions'),i=field('search',search);i.placeholder=k==='cities'?'بحث بالدولة أو المدينة':'بحث بالاسم أو المدينة';const submit=el('button','بحث');submit.type='submit';form.append(i,submit,button('تحديث',()=>void drawList()));form.onsubmit=e=>{e.preventDefault();search=i.value.trim();offset=0;void drawList()};list.append(form);
   if(k==='cities')list.append(el('p','الحسابات المؤكدة حسب الدولة والمدينة التي اختاروها، والفروع النشطة حسب عناوين الفروع. الحسابات دون مدينة ضمن غير محدد؛ اختلاف كتابة المدينة قد يفصل النتائج. الأرقام ليست تتبعاً لموقع الهاتف.','muted'));
   else if(k==='referrals')list.append(el('p','لا تعتمد الدعوة قبل تأكيد الحساب ونشاطه الأول. مؤشر النشاط دليل مبدئي؛ راجع الحالات المريبة قبل الاعتماد.','muted'));
   else list.append(el('p','يُمنح التقدير غير المالي للحسابات المؤكدة ذات النشاط. يمكنك إلغاء الشارة.','muted'));
   const wrapper=el('div',null,'table-wrap'),table=el('table'),head=el('thead'),hr=el('tr'),body=el('tbody');
   const columns=k==='cities'?['الدولة والمدينة','الحسابات','زبائن','حلاقون','أصحاب صالونات','متاجر','جديد 30 يوماً','عبر الدعوات','معتمدة','فروع نشطة']:k==='referrals'?['المدعو','الداعي','المدينة','البريد المؤكد','النشاط','الحالة','الإجراء']:['الاسم','النوع','المدينة','النشاط','الشارة','الإجراء'];
   columns.forEach(v=>hr.append(el('th',v)));head.append(hr);
   for(const row of rows||[]){const tr=el('tr');
    if(k==='cities')rowCells(tr,[city(row),...['accounts','customers','barbers','owners','suppliers','new_30d','referred','approved','branches'].map(key=>number(row[key]))]);
    else if(k==='referrals'){const actions=el('div',null,'growth-actions');const approve=button('اعتماد الدعوة',()=>{if(confirm('اعتماد الدعوة كتقدير غير مالي؟'))void mutate('review',{invited_id:row.invited_id,state:'approved'})});approve.disabled=!row.activity||!row.verified||!row.inviter_verified||row.state==='approved';const reject=button('عدم اعتماد',()=>{if(confirm('إلغاء اعتماد الدعوة أو رفضها؟'))void mutate('review',{invited_id:row.invited_id,state:'rejected'})});reject.disabled=row.state==='rejected';actions.append(approve,reject);rowCells(tr,[row.invited_name+' · '+(roles[row.invited_role]||row.invited_role),row.inviter_name,city(row),row.verified?'مؤكد':'غير مؤكد',row.activity?'نشاط مسجل':'لا يوجد بعد',states[row.state],actions]);}
    else{const b=button(row.early?'إلغاء الشارة':'منح الشارة',()=>{if(confirm(row.early?'إلغاء شارة التقدير؟':'منح شارة تقدير غير مالية؟'))void mutate('recognition',{user_id:row.user_id,grant:!row.early})});b.disabled=!row.early&&(!data.early_enabled||!row.activity);rowCells(tr,[row.display_name,roles[row.role]||row.role,city(row),row.activity?'نشاط مسجل':'لا يوجد بعد',row.early?'مشارك مبكر':'—',b]);}
    body.append(tr)
   }
   if(!rows?.length){const tr=el('tr'),td=el('td','لا توجد نتائج.');td.colSpan=columns.length;tr.append(td);body.append(tr)}
   table.append(head,body);wrapper.append(table);list.append(wrapper);
   const pager=el('div',null,'growth-actions'),prev=button('السابق',()=>{offset=Math.max(0,offset-30);void drawList()}),next=button('التالي',()=>{offset+=30;void drawList()});prev.disabled=!offset;next.disabled=(rows?.length||0)<30;pager.append(prev,el('span','صفحة '+(offset/30+1)),next);list.append(pager);
  }catch(e){if(n===seq){list.replaceChildren(button('إعادة المحاولة',()=>void drawList()));feedback(e)}}
 }
 await refresh();
}
