import {el,link,price,uuid} from './salon-shared.js?v=022';
import {qrMatrix} from './qr-local.js';
const labels={available:'متاح للحجز',pending:'بانتظار التأكيد',confirmed:'محجوز',completed:'مكتمل',cancelled:'ملغى',no_show:'لم يحضر'};
const errors={not_authorized:'لا تملك صلاحية الوصول إلى هذا الفرع.',invalid_email:'أدخل بريداً إلكترونياً صحيحاً.',invalid_invite:'الدعوة غير صالحة أو منتهية أو ليست مخصصة لبريدك.',cashier_verified_required:'أكد بريدك الإلكتروني وسجّل الدخول بحساب كاشير.',invalid_pairing:'رمز الربط منتهي أو مستخدم. اطلب رابطاً جديداً من صاحب الصالون.',invalid_timezone:'اختر منطقة زمنية صحيحة.',invite_limit:'بلغت الحد الأقصى للدعوات المعلقة.',device_limit:'بلغت الحد الأقصى للشاشات المرتبطة بهذا الفرع.'};
const msg=e=>errors[e?.message]||'تعذر الاتصال، تحقق من الإنترنت وحاول مجدداً.';
export async function opsRpc(db,name,args={}){const {data,error}=await db.rpc(name,args);if(error)throw error;return data}
function action(text,fn,cls=''){const b=el('button',text,cls);b.type='button';b.onclick=fn;return b}
function input(name,type='text',value=''){const i=el('input');i.name=name;i.type=type;i.value=value;return i}
function field(title,node){const l=el('label',title);l.append(node);return l}
function box(title,cls='card'){const d=el('div',null,cls);d.append(el('h2',title));return d}
function state(v){return el('span',labels[v]||v||'—','ops-status ops-'+v)}
function formatTime(value,zone){return new Intl.DateTimeFormat('ar',{timeZone:zone,hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).format(new Date(value))}
function dateKey(value,zone){const p=new Intl.DateTimeFormat('en-CA',{timeZone:zone,year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date(value));const o=Object.fromEntries(p.map(x=>[x.type,x.value]));return o.year+'-'+o.month+'-'+o.day}
function translatedDate(date){return new Intl.DateTimeFormat('ar',{timeZone:'UTC',weekday:'long',day:'numeric',month:'long'}).format(new Date(date+'T12:00:00Z'))}
function isOn(e,day,zone){return dateKey(e.starts_at,zone)<=day&&dateKey(new Date(Date.parse(e.ends_at)-1),zone)>=day}
function row(title,body){const d=el('div',null,'ops-line');d.append(el('strong',title),body);return d}
function table(headers,rows){const wrap=el('div',null,'ops-table-wrap'),t=el('table',null,'ops-table'),th=el('thead'),head=el('tr');headers.forEach(v=>head.append(el('th',v)));th.append(head);const tb=el('tbody');rows.forEach(values=>{const tr=el('tr');values.forEach(v=>{const td=el('td');if(v instanceof Node)td.append(v);else td.textContent=v??'—';tr.append(td)});tb.append(tr)});t.append(th,tb);wrap.append(t);return wrap}
function money(value,currency){return value==null||!currency?'—':price(value,currency)}
async function copy(value,status){try{await navigator.clipboard.writeText(value);status.textContent='تم النسخ.'}catch{status.textContent='انسخ النص يدوياً من الحقل.'}}
function shareCode(container,code,type,status){container.replaceChildren();const isScreen=type==='screen';const url=new URL('./overview.html',location.href);url.hash='pair='+code;const value=isScreen?url.href:code;
 const title=el('strong',isScreen?'رابط ربط الشاشة — صالح لمدة 15 دقيقة ولاستخدام واحد':'رمز دعوة الموظف — صالح لمدة 24 ساعة ولاستخدام واحد');
 const output=input('share','text',value);output.readOnly=true;output.dir='ltr';output.setAttribute('aria-label',isScreen?'رابط ربط الشاشة':'رمز دعوة الكاشير');output.onclick=()=>output.select();
 container.append(title,output,action('نسخ',()=>void copy(value,status)));
 if(isScreen){const a=link('فتح شاشة الربط على هذا الجهاز',value,'salon-action');a.target='_blank';a.rel='noopener noreferrer';container.append(a);
  const q=qrMatrix(value),canvas=el('canvas'),scale=4,quiet=4;canvas.width=canvas.height=(q.length+2*quiet)*scale;const ctx=canvas.getContext('2d');ctx.fillStyle='white';ctx.fillRect(0,0,canvas.width,canvas.height);ctx.fillStyle='black';for(let y=0;y<q.length;y++)for(let x=0;x<q.length;x++)if(q[y][x])ctx.fillRect((x+quiet)*scale,(y+quiet)*scale,scale,scale);canvas.setAttribute('aria-label','QR لربط شاشة الفرع');container.append(canvas)}
}
export function renderOverview(root,data){
 root.replaceChildren();if(!data){root.append(el('p','لا توجد بيانات حديثة.','ops-empty'));return}
 const zone=data.time_zone||'Europe/Istanbul',days=[['اليوم',data.today],['غداً',data.tomorrow]],events=data.events||[],barbers=data.barbers||[];
 const header=el('div',null,'ops-overview-title');const heading=el('div');heading.append(el('h2',data.shop+' · '+data.branch),el('p','توقيت الفرع: '+zone,'muted'));const live=el('div',null,'ops-clock');live.append(el('strong',formatTime(data.generated_at,zone)),el('small','آخر تحديث'));header.append(heading,live);
 const legend=el('div',null,'ops-legend');['available','confirmed','pending','completed','no_show'].forEach(v=>legend.append(state(v)));
 const grid=el('div',null,'ops-days');
 for(const [label,day] of days){const panel=el('section',null,'ops-day');const dayHeading=el('div',null,'ops-day-heading');dayHeading.append(el('h3',label),el('small',translatedDate(day)));panel.append(dayHeading);
  const dayEvents=events.filter(e=>isOn(e,day,zone)),available=dayEvents.filter(e=>e.state==='available').length,booked=dayEvents.filter(e=>['confirmed','pending'].includes(e.state)).length;
  const counts=el('div',null,'ops-counts');counts.append(el('span',available+' أوقات منشورة متاحة','ops-count free'),el('span',booked+' حجوزات','ops-count booked'));panel.append(counts);
  if(!barbers.length)panel.append(el('p','لا يوجد حلاقون مرتبطون بالفرع بعد.','ops-empty'));
  for(const b of barbers){const card=el('article',null,'ops-barber'),name=el('h4',b.barber);card.append(name);const list=dayEvents.filter(e=>e.barber_id===b.barber_id);
   if(!list.length)card.append(el('p','لا مواعيد منشورة أو حجوزات','ops-empty'));
   for(const e of list){const item=el('div',null,'ops-event ops-event-'+e.state);const time=el('time',formatTime(e.starts_at,zone)+' – '+formatTime(e.ends_at,zone));time.dir='ltr';const detail=el('div');detail.append(el('strong',e.service||'خدمة'),state(e.state));item.append(time,detail);card.append(item)}panel.append(card)}
  grid.append(panel)}
 root.append(header,legend,grid,el('p','المتاح يعني وقتاً منشوراً فعلياً للحجز. الفترات غير المنشورة ليست أوقاتاً متاحة بالضرورة.','ops-note'));
}

export function mountOpsOwner(db,root){
 root.replaceChildren();const filter=el('select');filter.setAttribute('aria-label','الفرع');const status=el('p','','muted');status.setAttribute('role','status');const toolbar=el('div',null,'ops-toolbar');
 const title=el('div');title.append(el('h1','الكاشير وشاشة الفريق'),el('p','تحكم بدخول الكاشير والشاشات المشتركة لكل فرع.','muted'));toolbar.append(field('الفرع',filter),action('تحديث',()=>void load()));root.append(title,toolbar,status);
 const settings=el('div',null,'ops-settings'),zoneBox=box('توقيت الفرع'),zoneForm=el('form',null,'salon-owner-form'),zone=input('zone','text');zone.required=true;zone.maxLength=80;zone.dir='ltr';const zoneList=el('datalist');zoneList.id='opsTimezones';for(const z of ['Europe/Istanbul','Asia/Damascus','Asia/Riyadh','Asia/Dubai','Asia/Beirut','Europe/Berlin','Europe/Stockholm','UTC',...(Intl.supportedValuesOf?.('timeZone')||[])].filter((v,i,a)=>a.indexOf(v)===i)){const o=el('option');o.value=z;zoneList.append(o)}zone.setAttribute('list',zoneList.id);
 const zoneSubmit=el('button','حفظ التوقيت','primary');zoneSubmit.type='submit';zoneForm.append(field('المنطقة الزمنية',zone),zoneList,zoneSubmit);zoneBox.append(zoneForm);
 const inviteBox=box('دعوة كاشير'),inviteForm=el('form',null,'salon-owner-form'),email=input('email','email');email.dir='ltr';email.required=true;email.maxLength=254;const inviteButton=el('button','إنشاء رمز الدعوة','primary');inviteButton.type='submit';inviteForm.append(field('البريد الإلكتروني للموظف',email),inviteButton);const inviteShare=el('div',null,'ops-share');inviteBox.append(el('p','ينشئ الموظف حساب كاشير بهذا البريد ثم يؤكده ويكتب الرمز. لا يدخل إلى الإدارة.','muted'),inviteForm,inviteShare);
 const deviceBox=box('ربط تابلت أو شاشة'),deviceForm=el('form',null,'salon-owner-form'),label=input('label');label.required=true;label.minLength=2;label.maxLength=80;label.placeholder='مثال: تابلت المرايا';const deviceButton=el('button','إنشاء رابط و QR','primary');deviceButton.type='submit';deviceForm.append(field('اسم الجهاز',label),deviceButton);const deviceShare=el('div',null,'ops-share');deviceBox.append(el('p','افتح الرابط من الجهاز المطلوب أو امسح QR. صلاحية الجهاز 30 يوماً، ويمكن إلغاء ربطه فوراً.','muted'),deviceForm,deviceShare);settings.append(inviteBox,deviceBox,zoneBox);root.append(settings);
 const access=box('الأجهزة والموظفون المرتبطون'),accessList=el('div');access.append(accessList);const preview=box('معاينة شاشة الفريق'),overview=el('div',null,'ops-overview');preview.append(action('تحديث الجدول',()=>void refreshOverview()),overview);root.append(access,preview);
 let current=null,busy=false,data=null,seq=0;
 function controls(){const disabled=busy||!current;for(const f of [zoneForm,inviteForm,deviceForm])for(const e of f.elements)e.disabled=disabled;filter.disabled=busy||!data?.branches?.length}
 function draw(){const b=data?.branches.find(x=>x.id===current);zone.value=b?.time_zone||'Europe/Istanbul';accessList.replaceChildren();
  for(const [kind,heading,rows,describe] of [['cashier','الكاشير المرتبط',data?.cashiers||[],x=>x.name+' · '+x.email],['invite','الدعوات المعلقة',data?.invites||[],x=>x.email+' · دعوة صالحة'],['device','الشاشات',data?.devices||[],x=>x.label+' · '+(x.paired?'مرتبط':'بانتظار الربط')]]){
   accessList.append(el('h3',heading));const items=rows.filter(x=>x.branch_id===current);if(!items.length)accessList.append(el('p','لا توجد عناصر.','muted'));for(const x of items){const item=el('div',null,'ops-access-item');item.append(el('span',describe(x)),action('إلغاء الصلاحية',()=>{if(confirm('هل تريد إلغاء هذا الوصول؟'))void mutate('ops_revoke',{kind,item:x.id},'تم إلغاء الصلاحية.')}));accessList.append(item)}
  }controls();
 }
 async function refreshOverview(){const branch=current,n=++seq;overview.replaceChildren();if(!branch)return;try{const d=await opsRpc(db,'ops_owner_overview',{branch});if(n===seq)renderOverview(overview,d)}catch(e){if(n===seq)overview.append(el('p',msg(e),'muted'))}}
 async function load(){busy=true;controls();status.textContent='جارٍ تحميل الفروع…';try{data=await opsRpc(db,'ops_owner_settings');const bs=data?.branches||[];if(!bs.some(b=>b.id===current))current=bs[0]?.id||null;filter.replaceChildren(...bs.map(b=>new Option(b.shop+' / '+b.name,b.id)));if(current)filter.value=current;draw();status.textContent=current?'':'أنشئ فرعاً نشطاً من قسم المؤسسة أولاً.';await refreshOverview()}catch(e){current=null;data=null;filter.replaceChildren();overview.replaceChildren();accessList.replaceChildren();status.textContent=msg(e)}finally{busy=false;controls()}}
 async function mutate(name,args,success,share=null){if(busy||!current)return;busy=true;controls();status.textContent='جارٍ الحفظ…';try{const result=await opsRpc(db,name,args);await load();if(share)shareCode(share=== 'screen'?deviceShare:inviteShare,result,share,status);status.textContent=success}catch(e){status.textContent=msg(e)}finally{busy=false;controls()}}
 filter.onchange=()=>{current=filter.value;inviteShare.replaceChildren();deviceShare.replaceChildren();draw();void refreshOverview()};
 zoneForm.onsubmit=e=>{e.preventDefault();void mutate('ops_set_zone',{branch:current,zone:zone.value.trim()},'تم حفظ توقيت الفرع.')};
 inviteForm.onsubmit=e=>{e.preventDefault();void mutate('ops_cashier_invite',{branch:current,email:email.value.trim()},'تم إنشاء رمز الدعوة. شاركه مع الموظف.','invite')};
 deviceForm.onsubmit=e=>{e.preventDefault();void mutate('ops_device_create',{branch:current,label:label.value.trim()},'تم إنشاء رابط الربط.','screen')};
 return load;
}

export function mountCashier(db,root,onAccess=()=>{}){
 root.replaceChildren();const h=el('h1','الكاشير'),desc=el('p','عرض الحجوزات والفواتير المسجلة فقط. لا تُعدَّل البيانات من هنا.','muted');const status=el('p','','muted');status.setAttribute('role','status');
 const join=box('ربط حسابك بالفرع'),form=el('form',null,'salon-owner-form'),code=input('code');code.dir='ltr';code.required=true;code.placeholder='رمز الدعوة من صاحب المحل';const joinButton=el('button','ربط حساب الكاشير','primary');joinButton.type='submit';form.append(field('رمز الدعوة',code),joinButton);join.append(form);
 const select=el('select');select.setAttribute('aria-label','الفرع');const toolbar=el('div',null,'ops-toolbar');toolbar.append(field('الفرع',select),action('تحديث',()=>void load()));const body=el('div');root.append(h,desc,join,toolbar,status,body);
 let branch=null,busy=false,seq=0,branches=[];
 function render(d){body.replaceChildren();const zone=d.time_zone;const summary=el('div',null,'ops-cash-summary');for(const t of d.totals||[]){const c=el('article',null,'card ops-total');c.append(el('small','المبلغ المدفوع اليوم · '+t.currency),el('strong',money(t.paid,t.currency)),el('span',t.receipt_count+' فواتير'),el('p','إجمالي الفواتير: '+money(t.gross,t.currency)+' · الخصومات: '+money(t.discount,t.currency),'muted'));summary.append(c)}
  body.append(el('h2','فواتير اليوم المدفوعة والمثبتة'),summary);if(!d.totals?.length)body.append(el('p','لا توجد فواتير مكتملة اليوم.','ops-empty'));
  if(d.receipts?.length)body.append(table(['الوقت','الزبون','الحلاق','الخدمة','الإجمالي','الخصم','المدفوع'],d.receipts.map(r=>[formatTime(r.completed_at,zone),r.customer,r.barber,r.service,money(r.gross,r.currency),money(r.discount,r.currency),money(r.paid,r.currency)])));
  for(const [title,day] of [['حجوزات اليوم',d.today],['حجوزات الغد',d.tomorrow]]){body.append(el('h2',title+' · '+translatedDate(day)));const rows=(d.appointments||[]).filter(a=>isOn(a,day,zone));if(rows.length)body.append(table(['الوقت','الزبون','الحلاق','الخدمة','الحالة','قيمة الحجز'],rows.map(a=>[formatTime(a.starts_at,zone),a.customer,a.barber,a.service,state(a.status),money(a.booking_price,a.booking_currency)])));else body.append(el('p','لا حجوزات.','ops-empty'))}
  body.append(el('p','قيمة الحجز ليست فاتورة نهائية. إجمالي اليوم يستند إلى الإيصالات المثبتة فقط؛ يعرض الجدول حتى 300 سجل لكل نوع. آخر تحديث: '+formatTime(d.generated_at,zone),'ops-note'));
 }
 async function load(){if(busy)return;const n=++seq;busy=true;select.disabled=true;status.textContent='جارٍ تحديث بيانات الكاشير…';try{branches=await opsRpc(db,'ops_cashier_branches')||[];if(n!==seq)return;if(!branches.some(b=>b.id===branch))branch=branches[0]?.id||null;select.replaceChildren(...branches.map(b=>new Option(b.shop+' / '+b.name,b.id)));if(branch){select.value=branch;const d=await opsRpc(db,'ops_cashier_data',{branch});if(n===seq){render(d);onAccess(true);status.textContent='محدث الآن · '+d.shop+' / '+d.branch}}else {body.replaceChildren();onAccess(false);status.textContent='لا توجد صلاحية كاشير نشطة. اطلب دعوة من صاحب المحل.'}}
  catch(e){body.replaceChildren();onAccess(false);status.textContent=msg(e)}finally{busy=false;select.disabled=!branches.length;}}
 select.onchange=()=>{branch=select.value;body.replaceChildren();void load()};
 form.onsubmit=async e=>{e.preventDefault();const id=uuid(code.value.trim());if(!id){status.textContent='أدخل رمز الدعوة كاملاً.';return}joinButton.disabled=true;try{await opsRpc(db,'ops_cashier_join',{code:id});code.value='';await load()}catch(e){status.textContent=msg(e)}finally{joinButton.disabled=false}};
 const timer=setInterval(()=>{if(!document.hidden)void load()},30000);window.addEventListener('pagehide',()=>clearInterval(timer),{once:true});window.addEventListener('online',()=>void load());document.addEventListener('visibilitychange',()=>{if(!document.hidden)void load()});return load;
}
