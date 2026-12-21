import {createClient} from './supabase.js';
import {el,link,price,rewardText,requestedSalon,requestedBranch,salonUrl,visitUrl,presenceDetails} from './salon-shared.js?v=023';
import {mountSalonDirectory} from './salon-directory.js?v=023';
const db=createClient('https://lhgkplxlupbmlmuaqykt.supabase.co','sb_publishable_xOhFBYhtDb48uyxH9YmoCQ_ZdX71t_m',{auth:{persistSession:false,autoRefreshToken:false,detectSessionInUrl:false,storageKey:'barber-public-guest'}});
import {mountBanner} from './commerce.js?v=023';
void mountBanner(db,document.querySelector('[data-ad-slot="bottom"]'));
const root=document.querySelector('#salonContent'),shop=requestedSalon(),selectedBranch=requestedBranch();
function unavailable(msg){root.replaceChildren(el('h1',msg),link('العودة إلى دليل الصالونات','./salon.html','salon-action'))}
if(!shop){
 if(new URL(location.href).searchParams.has('shop'))unavailable('رابط الصالون غير صالح.');
 else{root.replaceChildren(el('h1','اعثر على صالونك'),el('p','تصفح الخدمات والأسعار قبل تسجيل الدخول.','muted'));const directory=el('div');root.append(directory);await mountSalonDirectory(db,directory);}
}else{
 try{
  const {data,error}=await db.rpc('salon_page',{shop});if(error)throw error;
  if(!data)unavailable('هذه الصفحة غير منشورة حالياً.');
  else{
   document.title=data.name+' — Barber Ecosystem';
   const header=el('section',null,'salon-hero');header.append(el('div','✂','salon-hero-mark'),el('h1',data.name),el('p',data.description||'','salon-description'),link('أنا في الصالون الآن · تسجيل زيارة',visitUrl(shop,'auth.html',location.href,selectedBranch),'salon-action primary'),link('اطلع على المواعيد واحجز',salonUrl(shop,'index.html',location.href,selectedBranch),'salon-action'));
   root.replaceChildren(link('كل الصالونات','./salon.html','salon-back'),header);
   if(data.rewards?.length){const offers=el('section',null,'salon-offers');offers.append(el('h2','هدايا زياراتك القادمة'));for(const reward of data.rewards)offers.append(el('p',rewardText(reward),'salon-offer'));root.append(offers);}
   const title=el('h2','الفروع والخدمات');root.append(title);
   for(const branch of [...(data.branches||[])].sort((a,b)=>Number(b.id===selectedBranch)-Number(a.id===selectedBranch))){
    const card=el('section',null,'card salon-branch');card.append(el('h3',branch.name),el('p',[branch.address,branch.city,branch.country].filter(Boolean).join(' · '),'muted'),presenceDetails(branch));
    for(const service of branch.services||[]){const row=el('div',null,'salon-service');const desc=el('div');desc.append(el('strong',service.name),el('small',service.duration+' دقيقة','muted'));row.append(desc,el('strong',price(service.price,service.currency)));card.append(row)}
    if(!branch.services?.length)card.append(el('p','لم تُنشر خدمات هذا الفرع بعد.','muted'));
    card.append(link('تسجيل زيارة في هذا الفرع',visitUrl(shop,'auth.html',location.href,branch.id),'salon-action'),link('عرض مواعيد هذا الفرع',salonUrl(shop,'index.html',location.href,branch.id),'salon-action'));root.append(card);
   }
   const bottom=link('حجز موعد',salonUrl(shop,'index.html',location.href,selectedBranch),'salon-action primary');root.append(bottom);
  }
 }catch{unavailable('تعذر تحميل الصفحة. تحقق من الاتصال ثم أعد المحاولة.')}
}
