import {readImage} from './commerce.js?v=023';
const el=(tag,t,cls)=>{const e=document.createElement(tag);if(t!=null)e.textContent=t;if(cls)e.className=cls;return e};
const btn=(t,fn,cls)=>{const b=el('button',t,cls);b.type='button';b.onclick=fn;return b};
async function req(db,action,payload={}){const {data,error}=await db.rpc('visit_review',{action,payload});if(error)throw error;return data}
const msg=e=>({invalid_rating:'اختر تقييمًا من نجمة إلى خمس نجوم.',rating_unavailable:'هذه الزيارة غير مؤهلة أو تم تقييمها مسبقًا. حدّث قائمة التقييمات.',invalid_photo:'اختر صورة JPEG أو PNG أو WebP صالحة.',image:'تعذر ضغط الصورة. اختر صورة أصغر بصيغة JPEG أو PNG أو WebP.',not_authorized:'لا تملك صلاحية تنفيذ هذا الطلب.'}[e?.message]||'تعذر الحفظ. تحقق من اتصالك وحاول مجددًا.');
const validPhoto=v=>typeof v==='string'&&((v.length<=105000&&/^data:image\/jpeg;base64,[A-Za-z0-9+/]+={0,2}$/.test(v))||(v.length<=1000&&/^https:\/\/lhgkplxlupbmlmuaqykt\.supabase\.co\/storage\/v1\/object\/public\/[A-Za-z0-9_./%-]+$/.test(v)));
function avatar(photo,name,kind){
 const box=el('div',null,'review-avatar '+kind),fallback=el('span',kind==='salon'?'⌂':String(name||'ح').trim().slice(0,1)||'ح');fallback.setAttribute('aria-hidden','true');box.append(fallback);
 if(validPhoto(photo)){const img=el('img');img.src=photo;img.alt='صورة '+name;img.decoding='async';img.referrerPolicy='no-referrer';img.onerror=()=>img.remove();box.append(img)}return box;
}
const labels=['غير راضٍ','مقبول','جيد','جيد جدًا','ممتاز'];
function ratingCard(kind,title,name,sub,photo,prior){
 const field=el('fieldset',null,'review-target '+kind);const legend=el('legend',title);field.append(legend);
 const identity=el('div',null,'review-identity'),copy=el('div');copy.append(el('strong',name),el('small',sub));identity.append(avatar(photo,name,kind),copy);field.append(identity);
 const stars=el('div',null,'review-stars');stars.setAttribute('role','radiogroup');stars.setAttribute('aria-label',title);const rating=el('p',prior?'تم التقييم · '+prior+' / 5':'اختر عدد النجوم','review-rating-label');rating.id='visit-review-'+kind+'-value';stars.setAttribute('aria-describedby',rating.id);
 let selected=prior==null?0:Number(prior);
 for(let n=1;n<=5;n++){const star=btn('★',()=>{if(prior!=null)return;selected=n;render();},'review-star');star.setAttribute('role','radio');star.setAttribute('aria-label',title+' · '+n+' من 5');star.dataset.score=n;star.disabled=prior!=null;star.onkeydown=e=>{if(prior!=null)return;if(['ArrowRight','ArrowLeft','ArrowUp','ArrowDown','Home','End'].includes(e.key)){e.preventDefault();selected=e.key==='Home'?1:e.key==='End'?5:Math.max(1,Math.min(5,(selected||n)+(['ArrowLeft','ArrowUp'].includes(e.key)?1:-1)));render();stars.children[selected-1].focus()}};stars.append(star)}
 function render(){[...stars.children].forEach((b,i)=>{b.classList.toggle('chosen',i<selected);b.setAttribute('aria-checked',String(i+1===selected));b.tabIndex=i+1===(selected||1)?0:-1});if(prior==null)rating.textContent=selected?labels[selected-1]+' · '+selected+' / 5':'اختر عدد النجوم'}
 render();field.append(stars,rating);return {field,get:()=>prior==null?selected||null:null};
}
export function mountReviewCustomer(db,root){
 let dialog=null,busy=false,checking=false,closed=new Set();
 function show(d,auto=false){
  if(!d?.appointment_id||dialog||document.hidden||document.querySelector('dialog[open]'))return;
  if(d.salon_stars!=null&&d.barber_stars!=null)return;
  const modal=dialog=el('dialog',null,'reward-dialog visit-review-dialog');modal.setAttribute('aria-labelledby','visitReviewTitle');modal.dir='rtl';
  const accent=el('span','✦','review-accent');accent.setAttribute('aria-hidden','true');
  const title=el('h2','كيف كانت تجربتك اليوم؟');title.id='visitReviewTitle';
  const intro=el('p','رأيك يصنع الفرق. شاركنا تقييمك لنواصل تقديم أفضل تجربة لك، ونسعد برؤيتك في زيارتك القادمة.','review-intro');
  const salon=ratingCard('salon','تقييم الصالون',d.shop,d.branch||'تجربتك في الصالون',d.salon_photo,d.salon_stars);
  const barber=ratingCard('barber','تقييم الحلاق',d.barber,d.service||'الخدمة المقدمة',d.barber_photo,d.barber_stars);
  const feedback=el('p','','review-feedback');feedback.setAttribute('role','status');
  const comment=el('textarea');comment.rows=2;comment.maxLength=500;comment.placeholder='ملاحظتك للحلاق (اختيارية)';comment.setAttribute('aria-label','ملاحظتك للحلاق');comment.hidden=d.barber_stars!=null;
  const close=()=>{modal.close();modal.remove();dialog=null};
  const lock=v=>{busy=v;for(const b of modal.querySelectorAll('button'))b.disabled=v||b.closest('fieldset')?.dataset.rated==='1';comment.disabled=v;};
  if(d.salon_stars!=null)salon.field.dataset.rated='1';if(d.barber_stars!=null)barber.field.dataset.rated='1';
  const submit=btn('إرسال التقييم',async()=>{
   if(busy)return;const s=salon.get(),b=barber.get();if(s==null&&b==null){feedback.textContent='اختر تقييمًا للصالون أو الحلاق أولًا.';return}
   lock(true);feedback.textContent='جارٍ حفظ رأيك…';
   try{await req(db,'submit',{appointment:d.appointment_id,salon_stars:s,barber_stars:b,barber_comment:b==null?'':comment.value.trim()});closed.add(d.appointment_id);modal.classList.add('review-thanks');modal.replaceChildren(el('span','✓','review-accent'),el('h2','شكرًا لك على رأيك!'),el('p','تقييمك يساعدنا في الارتقاء بتجربتك. ننتظر زيارتك القادمة بكل ترحيب.','review-intro'),btn('تم',()=>{busy=false;close();void refreshPage();},'primary'));busy=false}
   catch(e){feedback.textContent=msg(e);lock(false)}
  },'primary');
  const skip=btn('لاحقًا',async()=>{if(busy)return;lock(true);closed.add(d.appointment_id);try{await req(db,'dismiss',{appointment:d.appointment_id})}catch{}finally{busy=false;close();if(!auto)void refreshPage()}},'review-later');
  modal.addEventListener('cancel',e=>{e.preventDefault();if(!busy){if(modal.classList.contains('review-thanks')){close();void refreshPage()}else skip.click()}});
  modal.append(accent,title,intro,salon.field,barber.field,comment,feedback,submit,skip);document.body.append(modal);modal.showModal();
 }
 // The rewards wallet signals only after it has checked for and shown any celebration.
 async function check(){if(checking||dialog||document.hidden||document.querySelector('dialog[open]'))return;checking=true;try{const d=await req(db,'pending');if(d?.appointment_id&&!closed.has(d.appointment_id))show(d,true)}catch{}finally{checking=false}}
 window.addEventListener('review-ready',()=>void check());
 async function refreshPage(){
  if(!root||!root.classList.contains('active'))return;
  root.replaceChildren(el('h1','تقييم زياراتي'),el('p','قيّم الصالون والحلاق بصورة مستقلة بعد كل زيارة مدفوعة. اختيار التقييم اختياري، ولا يؤثر على هداياك.','muted'));
  const status=el('p','جارٍ التحميل…','muted');root.append(status);
  try{const rows=await req(db,'list');if(!Array.isArray(rows))throw Error('invalid_response');status.textContent=rows.length?'':'لا توجد زيارات مدفوعة مؤهلة للتقييم بعد.';
   for(const d of rows){const card=el('article',null,'card review-history');card.append(el('h2',d.shop),el('p',[d.barber,d.service,new Date(d.completed_at).toLocaleDateString('ar')].filter(Boolean).join(' · '),'muted'),el('p','الصالون: '+(d.salon_stars==null?'لم يُقيّم':'★ '+d.salon_stars+' / 5')),el('p','الحلاق: '+(d.barber_stars==null?'لم يُقيّم':'★ '+d.barber_stars+' / 5')));
    if(d.salon_stars==null||d.barber_stars==null)card.append(btn('تقييم الزيارة',async()=>{try{show(await req(db,'detail',{appointment:d.appointment_id}))}catch(e){status.textContent=msg(e)}},'primary'));root.append(card)}
  }catch(e){status.textContent=msg(e)}
 }
 return refreshPage;
}
export function mountReviewPhotos(db,root,role){
 let generation=0;const barber=role==='barber';
 async function load(){
  const gen=++generation;root.replaceChildren(el('h2',barber?'صورتي الشخصية':'صور الصالونات وتقييمات الزبائن'),el('p',barber?'تظهر الصورة للزبائن الذين تلقّوا خدمة منك عند تقييم زيارتهم.':'صورة لكل صالون تظهر للزبون في نافذة تقييم زيارته.','muted'));const status=el('p','جارٍ التحميل…','muted');status.setAttribute('role','status');root.append(status);
  try{const rows=await req(db,'photo_settings');if(gen!==generation)return;status.textContent=rows.length?'':'لا توجد صالونات لديك.';
   for(const x of rows){const row=el('article',null,'review-photo-setting'),identity=el('div',null,'review-identity'),copy=el('div');copy.append(el('strong',x.name));if(!barber)copy.append(el('small',Number(x.total)>0?'★ '+x.average+' / 5 · '+x.total+' تقييم موثّق':'لا توجد تقييمات موثّقة بعد'));identity.append(avatar(x.photo,x.name,barber?'barber':'salon'),copy);
    const form=el('form'),file=el('input');file.type='file';file.accept='image/jpeg,image/png,image/webp';file.required=true;file.setAttribute('aria-label',barber?'اختر صورتك الشخصية':'اختر صورة الصالون '+x.name);const consent=el('label',null,'review-photo-consent'),check=el('input');check.type='checkbox';check.required=true;consent.append(check,el('span','أملك حق نشر هذه الصورة وأوافق على إظهارها للزبائن.'));const save=el('button','حفظ الصورة','primary');save.type='submit';form.append(file,consent,save);row.append(identity,form);
    form.onsubmit=async e=>{e.preventDefault();if(save.disabled)return;save.disabled=true;try{const jpg=await readImage(file.files[0]);if(!jpg)throw Error('invalid_photo');await req(db,'photo_save',{id:x.id,photo:jpg});await load()}catch(e){status.textContent=msg(e);save.disabled=false}};
    if(x.photo)row.append(btn('إزالة الصورة',async()=>{try{await req(db,'photo_save',{id:x.id,photo:null});await load()}catch(e){status.textContent=msg(e)}}));root.append(row)}
  }catch(e){if(gen===generation)status.textContent=msg(e)}
 }
 return load;
}
