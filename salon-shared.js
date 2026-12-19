export const uuid = v => typeof v==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(v)?v:null;
export function requestedSalon(url=location.href){return uuid(new URL(url).searchParams.get('shop'))}
export function salonUrl(id,page='salon.html',base=location.href){
 const u=new URL('./'+page,base);if(uuid(id))u.searchParams.set('shop',id);return u;
}
export function el(tag,text,cls){const n=document.createElement(tag);if(text!=null)n.textContent=text;if(cls)n.className=cls;return n}
export function link(text,href,cls){const n=el('a',text,cls);n.href=String(href);return n}
export function price(value,currency){return new Intl.NumberFormat('ar',{maximumFractionDigits:2}).format(Number(value))+' '+String(currency).trim()}
export function rewardText(r){
 const gift=r.kind==='service'?'خدمة '+r.service+' مجاناً':r.kind==='percent'?r.value+'% من المبلغ المدفوع':price(r.value,r.currency)+' هدية';
 return gift+' بعد '+r.visits+' زيارة مؤهلة · صلاحية '+r.days+' يوم · في الزيارة التالية فاتورة مدفوعة تتجاوز '+price(r.min_total,r.currency)+' وقيمة الهدية.';
}
