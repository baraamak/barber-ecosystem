import {el,link,salonUrl,requestedSalon} from './salon-shared.js';
export function mountSalonDirectory(db,root){
 const form=el('form',null,'salon-search');const input=el('input');input.type='search';input.placeholder='ابحث باسم الصالون أو المدينة أو الخدمة';input.setAttribute('aria-label','البحث عن صالون');input.maxLength=120;
 const button=el('button','بحث','primary');button.type='submit';form.append(input,button);
 const result=el('div',null,'salon-grid');result.setAttribute('aria-live','polite');
 let sequence=0;root.replaceChildren(form,result);
 async function load(){
  const current=++sequence;result.textContent='جارٍ تحميل الصالونات…';button.disabled=true;
  try{
   const {data,error}=await db.rpc('salon_directory',{search:input.value.trim(),max_results:100});
   if(error)throw error;if(current!==sequence)return;
   result.replaceChildren();
   if(!data?.length){result.append(el('p',input.value?'لا توجد صالونات مطابقة.':'لم ينشر أي صالون صفحته العامة بعد.','muted'));return;}
   for(const shop of data){
    const card=el('article',null,'salon-card card');const mark=el('div','✂','salon-mark');mark.setAttribute('aria-hidden','true');
    const detail=el('div');detail.append(el('h3',shop.name),el('p',(shop.cities||[]).join(' · ')||'الموقع لدى الصالون','muted'));
    if(shop.description)detail.append(el('p',shop.description,'salon-description'));
    detail.append(el('small',shop.branch_count+' فرع متاح'));card.append(mark,detail,link('عرض الصالون',salonUrl(shop.id),'salon-action'));result.append(card);
   }
  }catch{if(current===sequence)result.textContent='تعذر تحميل دليل الصالونات. حاول مرة أخرى.';}
  finally{if(current===sequence)button.disabled=false;}
 }
 form.onsubmit=e=>{e.preventDefault();void load()};return load();
}
export function mountSalonOwner(db,root){
 const select=root.querySelector('select'), description=root.querySelector('textarea'), enabled=root.querySelector('input[type=checkbox]'),save=root.querySelector('button[type=submit]'),form=root.querySelector('form'),message=root.querySelector('[role=status]'),preview=root.querySelector('#salonShare');
 let rows=[],working=false,seq=0;
 const update=()=>{
  const row=rows.find(s=>s.id===select.value);description.value=row?.description||'';enabled.checked=!!row?.enabled;save.disabled=!row||working;description.disabled=enabled.disabled=!row||working;
  preview.replaceChildren();
  if(!row||!row.enabled)return;
  const url=salonUrl(row.id);
  const input=el('input');input.readOnly=true;input.dir='ltr';input.value=url.href;input.setAttribute('aria-label','رابط الصالون');
  const actions=el('div',null,'salon-share-actions');
  const copy=el('button','نسخ الرابط');copy.type='button';copy.onclick=async()=>{try{await navigator.clipboard.writeText(url.href);message.textContent='تم نسخ الرابط.'}catch{input.select();message.textContent='حدد الرابط وانسخه يدوياً.'}};
  const share=el('button','مشاركة');share.type='button';share.hidden=!navigator.share;share.onclick=async()=>{try{await navigator.share({title:row.name,url:url.href})}catch{}};
  actions.append(copy,share,link('فتح الصفحة',url,'salon-action'));
  preview.append(el('h3','رابط الصالون ورمز QR'),input,actions);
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
