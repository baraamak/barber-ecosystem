import {el,link,price} from './salon-shared.js?v=022';
export const audiences={guest:'زوار الدليل العام',customer:'الزبائن',barber:'الحلاقون',shop_owner:'أصحاب الصالونات',supplier:'متاجر الأدوات',cashier:'موظفو الكاشير',tablet:'شاشات الصالونات'};
const modes={direct:'إعلانات مباشرة فقط',google_fallback:'مباشرة أولاً ثم Google مستقبلاً',google_only:'Google فقط (غير متصل)',off:'إيقاف الإعلانات'};
const categories={tools:'أدوات وأجهزة الحلاقة',care:'منتجات العناية',furniture:'أثاث وتجهيزات',consumables:'مستلزمات استهلاكية',other:'أخرى'};
const states={awaiting_payment:'بانتظار ربط الدفع',active_trial:'نشط تجريبياً — بدون دفع',active_paid:'نشط مدفوع',expired:'منتهٍ',stopped:'موقوف',cancelled:'ملغى'};
const err={not_authorized:'لا تملك الصلاحية.',price_changed:'تغير السعر. حدّث البيانات قبل إعادة الطلب.',slot_unavailable:'هذا الجمهور لا يستقبل إعلانات مباشرة الآن.',request_limit:'لديك عشرة طلبات معلقة. ألغِ طلباً قبل إنشاء آخر.',product_limit:'الحد التجريبي 100 منتج لكل متجر.'};
const say=e=>err[e?.message]||'تعذر إتمام العملية. تحقق من البيانات والاتصال.';
function button(text,fn,cls){const b=el('button',text,cls);b.type='button';b.onclick=fn;return b}
async function rpc(db,n,a){const {data,error}=await db.rpc(n,a);if(error)throw error;return data}
const validUrl=value=>{try{const u=new URL(value);return u.protocol==='https:'&&!u.username&&!u.password?u.href:null}catch{return null}};
export function safeImage(value){if(typeof value!=='string'||!/^data:image\/jpeg;base64,[A-Za-z0-9+/]+={0,2}$/.test(value)||value.length>105000)return null;const img=el('img');img.src=value;img.alt='';img.loading='lazy';img.decoding='async';return img}
export async function readImage(file){
 if(!file)return null;if(file.size>12*1024*1024||!['image/jpeg','image/png','image/webp'].includes(file.type))throw Error('image');
 const url=URL.createObjectURL(file);
 try{const image=new Image();image.src=url;await image.decode();if(!image.naturalWidth||!image.naturalHeight||image.naturalWidth*image.naturalHeight>40000000)throw Error('image');
  const canvas=document.createElement('canvas');const scale=Math.min(1,720/Math.max(image.naturalWidth,image.naturalHeight));canvas.width=Math.max(1,Math.round(image.naturalWidth*scale));canvas.height=Math.max(1,Math.round(image.naturalHeight*scale));
  const ctx=canvas.getContext('2d');ctx.fillStyle='#fff';ctx.fillRect(0,0,canvas.width,canvas.height);ctx.drawImage(image,0,0,canvas.width,canvas.height);
  for(const q of [.8,.65,.5,.35,.2]){const jpg=canvas.toDataURL('image/jpeg',q);if(jpg.length<=105000)return jpg}throw Error('image');
 }finally{URL.revokeObjectURL(url)}
}
function storeUrl(id){const u=new URL('./suppliers.html',location.href);if(id)u.searchParams.set('store',id);return u.href}
function productCard(p,{owner=false}={}){
 const card=el('article',null,'card product-card');const img=safeImage(p.image_data);if(img)card.append(img);else card.append(el('div','✂','product-placeholder'));
 const detail=el('div',null,'product-detail');detail.append(el('h3',p.name),el('small',categories[p.category]||p.category,'muted'),el('p',p.description||'','muted'),el('strong',p.price!=null?price(p.price,p.currency):'السعر عند التواصل','product-price'));
 if(!owner){detail.append(el('p',[p.store_name,p.city].filter(Boolean).join(' · '),'muted'),link('صفحة المورد',storeUrl(p.store_id),'salon-action'));
 const url=validUrl(p.website);if(url){const a=link('موقع المورد والتواصل',url,'salon-action');a.target='_blank';a.rel='noopener noreferrer';detail.append(a)}}
 else detail.append(el('small',p.published?'منشور':'مسودة غير منشورة','muted'));
 card.append(detail);return card;
}
export function mountSupplierMarket(db,root,store=null){
 const form=el('form',null,'salon-search'),search=el('input'),submit=el('button','بحث','primary');search.type='search';search.placeholder='ابحث عن منتج أو مورد أو مدينة';search.maxLength=120;search.setAttribute('aria-label','بحث المنتجات');submit.type='submit';form.append(search,submit);
 const seller=el('div'),grid=el('div',null,'product-grid'),msg=el('p','','muted'),more=button('عرض المزيد',()=>void load(false));more.hidden=true;
 let offset=0,query='',seq=0;
 root.replaceChildren(seller,form,msg,grid,more);
 async function load(reset=true){
  const n=++seq;if(reset){offset=0;query=search.value.trim();grid.replaceChildren();msg.textContent='جارٍ تحميل المنتجات…'}submit.disabled=more.disabled=true;more.hidden=true;
  try{const d=await rpc(db,'supplier_market',{search:query,store,page_offset:offset});if(n!==seq)return;
   if(store&&reset){seller.replaceChildren();if(d?.store){seller.append(el('h2',d.store.name),el('p',[d.store.city,d.store.description].filter(Boolean).join(' · '),'muted'));const url=validUrl(d.store.website);if(url){const a=link('موقع المورد',url,'salon-action');a.target='_blank';a.rel='noopener noreferrer';seller.append(a)} }else{seller.append(el('p','هذه الصفحة غير منشورة أو غير متاحة.','muted'))}}
   const rows=d?.products||[];for(const p of rows)grid.append(productCard(p));msg.textContent=reset&&!rows.length?'لا توجد منتجات منشورة مطابقة حالياً.':'';offset+=rows.length;more.hidden=rows.length!==20;
  }catch{if(n===seq){msg.textContent='تعذر تحميل المنتجات. حاول مرة أخرى.';more.hidden=reset}}
  finally{if(n===seq)submit.disabled=more.disabled=false;}
 }
 form.onsubmit=e=>{e.preventDefault();void load()};return load;
}
export function mountSupplierOwner(db,root){
 const sf=root.querySelector('#supplierStoreForm'),pf=root.querySelector('#supplierProductForm'),list=root.querySelector('#supplierProductList'),status=root.querySelector('#supplierStatus'),share=root.querySelector('#supplierShare'),preview=root.querySelector('#supplierImagePreview');
 let store=null,products=[],editing=null,image=null,busy=false,ready=false;
 const setBusy=v=>{busy=v;for(const e of [...sf.elements,...pf.elements])e.disabled=v||!ready;for(const e of pf.elements)e.disabled=v||!ready||!store;};
 function reflectImage(){preview.replaceChildren();const p=safeImage(image);if(p)preview.append(p);}
 function resetProduct(){editing=null;image=null;pf.reset();pf.elements.currency.value='TRY';pf.elements.published.checked=true;pf.querySelector('[type=submit]').textContent='إضافة المنتج';reflectImage();}
 function draw(){share.replaceChildren();if(store?.published){const a=link('صفحة متجري العامة',storeUrl(store.id),'salon-action');share.append(a,button('نسخ الرابط',async()=>{try{await navigator.clipboard.writeText(a.href);status.textContent='تم نسخ الرابط.'}catch{status.textContent='افتح الصفحة وانسخ رابطها.'}}))}
  list.replaceChildren();if(!products.length)list.append(el('p','لا توجد منتجات بعد.','muted'));for(const p of products){const item=productCard(p,{owner:true});item.append(button('تعديل',()=>{if(busy)return;editing=p.id;for(const name of ['name','category','description','currency'])pf.elements[name].value=p[name]||'';pf.elements.price.value=p.price??'';pf.elements.published.checked=p.published;image=p.image_data||null;pf.elements.photo.value='';pf.querySelector('[type=submit]').textContent='حفظ تعديلات المنتج';reflectImage();pf.scrollIntoView({behavior:'smooth',block:'start'})}));list.append(item)}}
 async function refresh(){ready=false;setBusy(true);status.textContent='جارٍ تحميل متجرك…';try{const d=await rpc(db,'supplier_settings');store=d?.store||null;products=d?.products||[];for(const n of ['name','city','description','website'])sf.elements[n].value=store?.[n]||'';sf.elements.published.checked=!!store?.published;ready=true;status.textContent=store?'':'احفظ معلومات المتجر أولاً.';resetProduct();draw()}catch(e){status.textContent=say(e)}finally{setBusy(false)}}
 sf.onsubmit=async e=>{e.preventDefault();if(busy||!ready)return;const f=sf.elements;const args={name:f.name.value.trim(),city:f.city.value.trim(),description:f.description.value.trim(),website:f.website.value.trim()||null,published:f.published.checked};setBusy(true);try{await rpc(db,'supplier_save',args);await refresh();status.textContent='تم حفظ المتجر.'}catch(e){status.textContent=say(e)}finally{setBusy(false)}};
 pf.elements.photo.onchange=async()=>{if(busy)return;setBusy(true);try{image=await readImage(pf.elements.photo.files[0]);reflectImage()}catch{status.textContent='اختر صورة JPEG أو PNG أو WebP بحجم مناسب.';pf.elements.photo.value=''}finally{setBusy(false)}};
 root.querySelector('#clearSupplierPhoto').onclick=()=>{image=null;pf.elements.photo.value='';reflectImage()};root.querySelector('#resetSupplierProduct').onclick=resetProduct;
 pf.onsubmit=async e=>{e.preventDefault();if(busy||!ready||!store)return;const f=pf.elements,args={product:editing,name:f.name.value.trim(),category:f.category.value,description:f.description.value.trim(),price:f.price.value===''?null:Number(f.price.value),currency:f.currency.value.trim().toUpperCase(),image_data:image,published:f.published.checked};setBusy(true);try{await rpc(db,'supplier_product_save',args);await refresh();status.textContent='تم حفظ المنتج.'}catch(e){status.textContent=say(e)}finally{setBusy(false)}};
 return refresh;
}

export function mountBannerConsole(db,root,isAdmin){
 const f=root.querySelector('#bannerRequestForm'),pf=root.querySelector('#bannerPolicyForm'),status=root.querySelector('#bannerStatus'),quote=root.querySelector('#bannerQuote'),history=root.querySelector('#bannerHistory'),preview=root.querySelector('#bannerPhotoPreview'),policyCard=root.querySelector('#bannerPolicyCard');
 let rows=[],campaigns=[],image=null,busy=false,loaded=false;
 policyCard.hidden=!isAdmin;
 function total(){const p=rows.find(x=>x.audience===f.elements.audience.value);return p?.daily_rate==null?null:Math.round(Number(p.daily_rate)*100)*Number(f.elements.days.value)/100;}
 function showImage(){preview.replaceChildren();const img=safeImage(image);if(img)preview.append(img)}
 function reflect(){
  const p=rows.find(x=>x.audience===f.elements.audience.value),available=p&&['direct','google_fallback'].includes(p.mode);
  quote.textContent=!available?'هذا الجمهور لا يستقبل إعلانات مباشرة.':total()==null?'لم تحدد المنصة سعر هذه المساحة بعد. يمكنك حفظ الطلب، دون دفع أو نشر.':'السعر المقترح: '+price(total(),p.currency)+' · الدفع غير مربوط بعد.';
  for(const x of f.elements)x.disabled=busy||!loaded;for(const x of pf.elements)x.disabled=busy||!loaded||!isAdmin;
  f.querySelector('[type=submit]').disabled=busy||!loaded||!available;
 }
 function reflectPolicy(){const row=rows.find(x=>x.audience===pf.elements.audience.value);pf.elements.mode.value=row?.mode||'direct';pf.elements.daily_rate.value=row?.daily_rate??'';pf.elements.currency.value=row?.currency||'TRY';}
 function draw(){
  history.replaceChildren();if(!campaigns.length)history.append(el('p','لا توجد طلبات إعلانية بعد.','muted'));
  for(const c of campaigns){const card=el('article',null,'card ad-history-card'),head=el('div',null,'ad-history-head');head.append(el('strong',c.advertiser+' · '+c.title),el('span',states[c.status]||c.status,'ad-state'));card.append(head,el('p',audiences[c.audience]+' · '+c.days+' أيام · '+(c.quoted_total==null?'السعر لم يحدد':price(c.quoted_total,c.currency)),'muted'));if(c.message)card.append(el('p',c.message));const img=safeImage(c.image_data);if(img)card.append(img);
   const stats=el('div',null,'ad-stats');for(const [label,num] of [['ظهور تقديري',c.impressions],['نقرات تقديرية',c.clicks]]){const i=el('div');i.append(el('strong',String(num||0)),el('small',label));stats.append(i)}card.append(stats);
   if(c.status==='awaiting_payment'&&c.quoted_total!=null&&c.currency==='TRY'){card.append(el('p',c.approved_for_payment_at?'تمت مراجعة الإعلان؛ ينتظر ربط بوابة الدفع.':'بانتظار مراجعة المحتوى قبل الدفع.','muted'));if(isAdmin)card.append(button(c.approved_for_payment_at?'إلغاء الموافقة على الدفع':'الموافقة على الإعلان للدفع',()=>mutate('banner_payment_review',{campaign:c.id,approved:!c.approved_for_payment_at},'تم تحديث مراجعة الإعلان. لم يتم تحصيل أي مبلغ.')));}
   if(isAdmin&&c.status==='awaiting_payment')card.append(button('تفعيل تجريبي دون دفع',()=>mutate('banner_activate_trial',{campaign:c.id},'تم تفعيل إعلان تجريبي.',true),'primary'));
   if(['awaiting_payment','active_trial','active_paid'].includes(c.status))card.append(button(c.status==='awaiting_payment'?'إلغاء الطلب':'إيقاف الإعلان',()=>mutate('banner_stop',{campaign:c.id},'تم إيقاف الطلب.',true)));
   history.append(card);
  }
 }
 async function refresh(){loaded=false;reflect();status.textContent='جارٍ تحميل المساحات الإعلانية…';try{const data=await rpc(db,'banner_settings');if(!data)throw Error('not_authorized');rows=data.policies||[];campaigns=data.campaigns||[];const old=f.elements.audience.value;f.elements.audience.replaceChildren(...rows.map(p=>new Option(audiences[p.audience],p.audience)));if(rows.some(p=>p.audience===old))f.elements.audience.value=old;const prev=pf.elements.audience.value;pf.elements.audience.replaceChildren(...rows.map(p=>new Option(audiences[p.audience],p.audience)));if(rows.some(p=>p.audience===prev))pf.elements.audience.value=prev;reflectPolicy();loaded=true;status.textContent='';draw()}catch(e){status.textContent=say(e)}finally{reflect()}}
 async function mutate(name,args,success,ask=false){if(busy)return;if(ask&&!confirm(name==='banner_activate_trial'?'تفعيل هذا الإعلان كتجربة مجانية فقط، وليس كعملية دفع؟':'تأكيد الإيقاف أو الإلغاء؟'))return;busy=true;reflect();try{await rpc(db,name,args);await refresh();status.textContent=success;}catch(e){status.textContent=say(e);if(e.message==='price_changed')await refresh()}finally{busy=false;reflect()}}
 f.elements.audience.onchange=f.elements.days.onchange=reflect;pf.elements.audience.onchange=reflectPolicy;
 f.elements.photo.onchange=async()=>{busy=true;reflect();try{image=await readImage(f.elements.photo.files[0]);showImage()}catch{status.textContent='اختر صورة JPEG أو PNG أو WebP بحجم مناسب.';f.elements.photo.value=''}finally{busy=false;reflect()}};
 root.querySelector('#clearBannerPhoto').onclick=()=>{image=null;f.elements.photo.value='';showImage()};
 f.onsubmit=async e=>{e.preventDefault();if(busy||!loaded||f.querySelector('[type=submit]').disabled)return;const a=f.elements,p=rows.find(x=>x.audience===a.audience.value);await mutate('banner_request',{advertiser:a.advertiser.value.trim(),title:a.title.value.trim(),message:a.message.value.trim(),target_url:a.target_url.value.trim()||null,image_data:image,audience:a.audience.value,days:Number(a.days.value),expected_total:total(),currency:p.currency},'تم حفظ الطلب بانتظار الدفع. لن يُنشر تلقائياً في النسخة التجريبية.');};
 pf.onsubmit=e=>{e.preventDefault();if(!isAdmin||busy)return;const a=pf.elements;void mutate('banner_policy_save',{audience:a.audience.value,mode:a.mode.value,daily_rate:a.daily_rate.value===''?null:Number(a.daily_rate.value),currency:a.currency.value.trim().toUpperCase()},'تم حفظ سياسة المساحة الإعلانية.');};
 root.querySelector('#bannerRefresh').onclick=()=>void refresh();
 return refresh;
}
// Do not load Google scripts or third-party requests. A future adapter can replace google_pending.
const bannerStates=new WeakMap();
export function clearBanner(slot){
 if(!slot)return;bannerStates.get(slot)?.observer?.disconnect();bannerStates.delete(slot);slot.replaceChildren();slot.dataset.source='empty';slot.classList.remove('banner-active');slot.setAttribute('aria-hidden','true');if(!document.querySelector('.banner-active'))document.body.classList.remove('has-active-banner');
}
export async function mountBanner(db,slot,{accessKey=null}={}){
 if(!slot)return;clearBanner(slot);const state={};bannerStates.set(slot,state);
 let viewer;try{if(!accessKey){viewer=sessionStorage.getItem('barber.bannerViewer.v1');if(!viewer){viewer=crypto.randomUUID();sessionStorage.setItem('barber.bannerViewer.v1',viewer)}}}catch{return;}
 try{const data=await rpc(db,accessKey?'ops_device_banner_pick':'banner_pick',accessKey?{access_key:accessKey}:{viewer});if(bannerStates.get(slot)!==state)return;
 slot.dataset.source=data?.source||'empty';if(!['direct_trial','direct_paid'].includes(data?.source)||!data.creative)return;
 const ad=data.creative;slot.removeAttribute('aria-hidden');slot.classList.add('banner-active');document.body.classList.add('has-active-banner');
 const panel=el('div',null,'banner-panel'),img=safeImage(ad.image_data);if(img)panel.append(img);
 const body=el('div',null,'banner-copy');body.append(el('small',(data.source==='direct_paid'?'إعلان ممول · ':'إعلان تجريبي · ')+ad.advertiser,'banner-label'),el('strong',ad.title),el('span',ad.message||''));panel.append(body);
 const event=clicked=>rpc(db,accessKey?'ops_device_banner_event':'banner_event',accessKey?{access_key:accessKey,campaign:ad.id,clicked}:{campaign:ad.id,viewer,clicked}).catch(()=>{});
 let viewed=false;const impression=()=>{if(viewed||bannerStates.get(slot)!==state)return Promise.resolve();viewed=true;return event(false)};
 const target=validUrl(ad.target_url);if(target){const a=link('التفاصيل',target,'salon-action');a.target='_blank';a.rel='noopener noreferrer sponsored';a.addEventListener('click',()=>{void impression().then(()=>event(true))});panel.append(a)}
 slot.replaceChildren(panel);
 if(typeof IntersectionObserver!=='undefined'){state.observer=new IntersectionObserver(entries=>{if(entries.some(x=>x.isIntersecting&&x.intersectionRatio>=.5)&&!document.hidden){void impression();state.observer.disconnect()}},{threshold:.5});state.observer.observe(slot);}
 }catch{if(bannerStates.get(slot)===state)clearBanner(slot);}
}
