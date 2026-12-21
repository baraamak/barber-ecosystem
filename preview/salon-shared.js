export const uuid = v => typeof v==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v)?v:null;
export function requestedSalon(url=location.href){return uuid(new URL(url).searchParams.get('shop'))}
export function requestedBranch(url=location.href){return uuid(new URL(url).searchParams.get('branch'))}
export function salonUrl(id,page='salon.html',base=location.href,branch=null){
 const u=new URL('./'+page,base);if(uuid(id)){u.searchParams.set('shop',id);if(uuid(branch))u.searchParams.set('branch',branch)}return u;
}
export function el(tag,text,cls){const n=document.createElement(tag);if(text!=null)n.textContent=text;if(cls)n.className=cls;return n}
export function link(text,href,cls){const n=el('a',text,cls);n.href=String(href);return n}
export function price(value,currency){return new Intl.NumberFormat('ar',{maximumFractionDigits:2}).format(Number(value))+' '+String(currency).trim()}
export function rewardText(r){
 const gift=r.kind==='service'?'خدمة '+r.service+' مجاناً':r.kind==='percent'?r.value+'% من المبلغ المدفوع':price(r.value,r.currency)+' هدية';
 return gift+' بعد '+r.visits+' زيارة مؤهلة · صلاحية '+r.days+' يوم · في الزيارة التالية فاتورة مدفوعة تتجاوز '+price(r.min_total,r.currency)+' وقيمة الهدية.';
}

export const receptionStates={walk_in:'متاح الآن · بدون موعد',wait:'مزدحم · يمكن الانتظار',appointment_only:'يجب حجز موعد',unavailable:'غير متاح الآن',unknown:'الحالة غير محدثة'};
export function statusBadge(row){const value=Object.hasOwn(receptionStates,row.state)?row.state:'unknown';return el('span',receptionStates[value],'reception-status status-'+value);}
export function presenceDetails(row){
 const box=el('div',null,'presence-details');box.append(statusBadge(row));
 if(row.state==='wait'&&row.wait_minutes!=null)box.append(el('small','انتظار تقريبي: '+row.wait_minutes+' دقيقة'));
 if(row.note&&row.state!=='unknown')box.append(el('p',row.note,'branch-note'));
 return box;
}

export function requestedVisit(url=location.href){return new URL(url).searchParams.get('visit')==='1'}
export function visitUrl(id,page='auth.html',base=location.href,branch=null){const u=salonUrl(id,page,base,branch);if(uuid(id))u.searchParams.set('visit','1');return u;}
