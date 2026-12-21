import {el,link,salonUrl,visitUrl,presenceDetails,rewardText} from './salon-shared.js?v=023';
export function mountSalonDirectory(db,root,{authenticated=false}={}){
 const form=el('form',null,'salon-search'),input=el('input'),button=el('button','بحث','primary');
 input.type='search';input.placeholder='اسم الصالون أو المدينة أو الخدمة';input.setAttribute('aria-label','البحث عن صالون');input.maxLength=120;button.type='submit';form.append(input,button);
 const controls=el('div',null,'nearby-controls'),locate=el('button','استخدم موقعي'),clear=el('button','إلغاء تحديد الموقع'),radius=el('select'),radiusLabel=el('label','المسافة'),info=el('p','استخدم موقعك لترتيب الفروع الأقرب، أو ابحث بالمدينة.','muted');
 locate.type=clear.type='button';clear.hidden=true;radiusLabel.hidden=true;radius.setAttribute('aria-label','نطاق المسافة');
 for(const km of [1,2,3,5,10,25,50])radius.append(new Option(km+' كم',String(km)));radius.value='2';radiusLabel.append(radius);controls.append(locate,radiusLabel,clear);
 const result=el('div',null,'salon-grid'),more=el('button','عرض المزيد');more.type='button';more.hidden=true;result.setAttribute('aria-live','polite');
 let sequence=0,origin=null,offset=0,query='',locating=false;const pageSize=30;
 const sponsored=el('section',null,'sponsored-section'),adList=el('div',null,'salon-grid');sponsored.hidden=true;sponsored.append(el('h2','صالونات مميزة'),adList);
 let viewer=null,featured=new Set();try{viewer=sessionStorage.getItem('barber.adViewer.v1');if(!viewer){viewer=crypto.randomUUID();sessionStorage.setItem('barber.adViewer.v1',viewer)}}catch{viewer=crypto.randomUUID?.()||null}
 root.replaceChildren(form,controls,info,sponsored,result,more);
 function render(row,ad=false){
  const card=el('article',null,'salon-card card branch-card');const mark=el('div','✂','salon-mark');mark.setAttribute('aria-hidden','true');
  const detail=el('div',null,'branch-summary');if(ad){card.classList.add('sponsored-card');detail.append(el('span','إعلان ممول · تجريبي','ad-badge'));}detail.append(el('h3',row.shop),el('p',[row.branch,row.city].filter(Boolean).join(' · '),'muted'));
  if(row.distance_km!=null)detail.append(el('small',row.distance_km<1?Math.round(row.distance_km*1000)+' م تقريباً':Number(row.distance_km).toFixed(1)+' كم تقريباً','salon-distance'));
  else if(origin)detail.append(el('small','الموقع غير محدد — لا نعرف مدى قربه','muted'));
  detail.append(presenceDetails(row),el('small',row.booking_available?'مواعيد حجز منشورة':'لا مواعيد منشورة حالياً',row.booking_available?'booking-yes':'muted'));
  if(ad&&row.promotion?.length){const rewards=el('div',null,'ad-promotion');rewards.append(el('strong','هدايا الزيارات القادمة'));for(const r of row.promotion)rewards.append(el('p',rewardText(r)));detail.append(rewards);}
  card.append(mark,detail);
  const actions=el('div',null,'branch-actions');
  if(row.public_page)actions.append(link('عرض الصالون',salonUrl(row.shop_id,'salon.html',location.href,row.branch_id),'salon-action'));
  if(authenticated||row.booking_available)actions.append(link(row.booking_available?'عرض المواعيد':'متابعة المواعيد',salonUrl(row.shop_id,'index.html',location.href,row.branch_id),'salon-action'+(row.booking_available?' primary':'')));
  if(ad)for(const a of actions.querySelectorAll('a'))a.addEventListener('click',e=>{
   if(e.metaKey||e.ctrlKey||e.shiftKey||e.altKey||e.button!==0)return;
   e.preventDefault();const dest=a.href;
   try{localStorage.setItem('barber.adReferral.v1',JSON.stringify({campaign:row.campaign_id,viewer,at:Date.now()}))}catch{}
   Promise.race([Promise.resolve(db.rpc('local_ad_click',{campaign:row.campaign_id,viewer})).catch(()=>{}),new Promise(resolve=>setTimeout(resolve,700))]).finally(()=>{location.href=dest});
  });
  card.append(actions);return card;
 }
 async function load(reset=true){
  const current=++sequence;if(reset){offset=0;query=input.value.trim();featured.clear();sponsored.hidden=true;adList.replaceChildren();result.replaceChildren(el('p','جارٍ تحميل الصالونات…','muted'))}button.disabled=more.disabled=true;more.hidden=true;
  try{
   const args={search:query,origin_lat:origin?.lat??null,origin_lon:origin?.lon??null,radius_km:Number(radius.value)};
   const [organic,ads]=await Promise.all([db.rpc('salon_nearby',{...args,page_offset:offset,page_size:pageSize}),reset&&origin&&viewer?Promise.resolve(db.rpc('local_ad_search',{...args,viewer})).catch(()=>null):null]);
   const {data,error}=organic;
   if(error)throw error;if(current!==sequence)return;if(reset)result.replaceChildren();
   if(reset&&Array.isArray(ads?.data)&&!ads.error){for(const row of ads.data.slice(0,3)){if(featured.has(row.branch_id))continue;featured.add(row.branch_id);adList.append(render(row,true));}sponsored.hidden=!featured.size;}
   if(!data?.length&&reset&&!featured.size){result.append(el('p',query||origin?'لا توجد فروع مطابقة. جرّب مسافة أكبر أو بحثاً آخر.':'لم تُدرج أي صالونات هنا بعد.','muted'));return;}
   for(const row of data||[])if(!featured.has(row.branch_id))result.append(render(row));offset+=(data||[]).length;more.hidden=(data||[]).length!==pageSize;
  }catch{if(current===sequence){if(reset)result.textContent='تعذر تحميل دليل الصالونات. حاول مرة أخرى.';else more.hidden=false;}}
  finally{if(current===sequence)button.disabled=more.disabled=false;}
 }
 locate.onclick=()=>{
  if(locating)return;if(!navigator.geolocation){info.textContent='تحديد الموقع غير متاح. ابحث بالمدينة.';return;}
  locating=true;locate.disabled=true;info.textContent='جارٍ تحديد الموقع بعد موافقتك…';
  navigator.geolocation.getCurrentPosition(p=>{locating=false;locate.disabled=false;origin={lat:Math.round(p.coords.latitude*1000)/1000,lon:Math.round(p.coords.longitude*1000)/1000};radiusLabel.hidden=clear.hidden=false;info.textContent='المسافات تقريبية بخط مستقيم. الإعلانات المميزة ضمن نطاقك، والفروع بلا موقع مسجل تظهر في النهاية.';void load()},()=>{locating=false;locate.disabled=false;info.textContent='لم نتمكن من تحديد موقعك. يمكنك البحث بالمدينة.'},{enableHighAccuracy:false,timeout:12000,maximumAge:60000});
 };
 clear.onclick=()=>{origin=null;radiusLabel.hidden=clear.hidden=true;info.textContent='تم إلغاء تحديد الموقع. ابحث بالاسم أو المدينة.';void load()};
 radius.onchange=()=>void load();form.onsubmit=e=>{e.preventDefault();void load()};more.onclick=()=>void load(false);return load();
}
export function mountSalonOwner(db,root){
 const select=root.querySelector('select'), description=root.querySelector('textarea'), enabled=root.querySelector('input[type=checkbox]'),save=root.querySelector('button[type=submit]'),form=root.querySelector('form'),message=root.querySelector('[role=status]'),preview=root.querySelector('#salonShare');
 let rows=[],working=false,seq=0;
 const update=()=>{
  const row=rows.find(s=>s.id===select.value);description.value=row?.description||'';enabled.checked=!!row?.enabled;save.disabled=!row||working;description.disabled=enabled.disabled=!row||working;
  preview.replaceChildren();
  if(!row||!row.enabled)return;
  const url=visitUrl(row.id);
  const input=el('input');input.readOnly=true;input.dir='ltr';input.value=url.href;input.setAttribute('aria-label','رابط الصالون');
  const actions=el('div',null,'salon-share-actions');
  const copy=el('button','نسخ الرابط');copy.type='button';copy.onclick=async()=>{try{await navigator.clipboard.writeText(url.href);message.textContent='تم نسخ الرابط.'}catch{input.select();message.textContent='حدد الرابط وانسخه يدوياً.'}};
  const share=el('button','مشاركة');share.type='button';share.hidden=!navigator.share;share.onclick=async()=>{try{await navigator.share({title:row.name,url:url.href})}catch{}};
  actions.append(copy,share,link('فتح الصفحة',salonUrl(row.id),'salon-action'));
  preview.append(el('h3','QR التسجيل السريع للزيارة'),el('p','ضع الرمز على الباب أو المرآة. يصل الزبون مباشرة إلى التسجيل والزيارة الخاصة بصالونك.','muted'),input,actions);
  const holder=el('div',null,'salon-qr');preview.append(holder);
  import('./qr-local.js').then(({qrMatrix})=>{
   if(!holder.isConnected)return;
   const matrix=qrMatrix(url.href), size=matrix.length+8, scale=12;const canvas=el('canvas');canvas.width=canvas.height=size*scale;canvas.setAttribute('aria-label','رمز QR لصفحة الصالون');const ctx=canvas.getContext('2d');ctx.fillStyle='#fff';ctx.fillRect(0,0,canvas.width,canvas.height);ctx.fillStyle='#000';
   for(let y=0;y<matrix.length;y++)for(let x=0;x<matrix.length;x++)if(matrix[y][x])ctx.fillRect((x+4)*scale,(y+4)*scale,scale,scale);
   const download=link('تنزيل QR للطباعة',canvas.toDataURL('image/png'),'salon-action');download.download='salon-qr.png';holder.append(canvas,download);
  }).catch(()=>{holder.textContent='تعذر إنشاء رمز QR؛ رابط المشاركة جاهز.'});
 };
 async function refresh(){
  const current=++seq;const old=select.value;save.disabled=true;message.textContent='جارٍ تحميل المحلات…';
  try{const {data,error}=await db.rpc('salon_settings');if(error)throw error;if(current!==seq)return;rows=data||[];select.replaceChildren(...rows.map(s=>new Option(s.name,s.id)));if(rows.some(s=>s.id===old))select.value=old;if(!rows.length)select.append(new Option('أنشئ محلاً أولاً',''));message.textContent=rows.length?'':'أنشئ محلاً وفرعاً أولاً.';update();}
  catch{if(current===seq){rows=[];select.replaceChildren(new Option('تعذر تحميل المحلات',''));update();message.textContent='تعذر تحميل إعدادات الصفحات.'}}
 }
 select.onchange=update;
 form.onsubmit=async e=>{
  e.preventDefault();const id=select.value;if(working||!rows.some(s=>s.id===id))return;
  const text=description.value.trim(),publish=enabled.checked;
  working=true;save.disabled=select.disabled=description.disabled=enabled.disabled=true;message.textContent='جارٍ الحفظ…';
  try{const {error}=await db.rpc('salon_publish',{shop:id,intro:text,enabled:publish});if(error)throw error;await refresh();message.textContent=publish?'تم نشر الصفحة. يمكنك مشاركة الرابط.':'تم إيقاف عرض الصفحة العامة.';}
  catch(e){message.textContent=e.message==='active_branch_required'?'أضف فرعاً نشطاً قبل النشر.':'تعذر حفظ الصفحة؛ تحقق من الصلاحية والاتصال.'}
  finally{working=false;select.disabled=false;update();}
 };
 return refresh;
}
