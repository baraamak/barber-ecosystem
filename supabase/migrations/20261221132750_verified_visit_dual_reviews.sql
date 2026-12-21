-- Separate verified salon and barber ratings; one per paid appointment.
create table private.salon_ratings(
 appointment_id uuid primary key references public.appointments(id) on delete cascade,
 customer_id uuid not null references auth.users(id) on delete cascade,
 shop_id uuid not null references public.shops(id) on delete cascade,
 stars smallint not null check(stars between 1 and 5),
 created_at timestamptz not null default now()
);
create index salon_ratings_shop_idx on private.salon_ratings(shop_id,created_at desc);
create table private.review_dismissals(
 appointment_id uuid primary key references public.appointments(id) on delete cascade,
 dismissed_at timestamptz not null default now()
);
create table private.salon_review_photos(
 shop_id uuid primary key references public.shops(id) on delete cascade,
 image_data text not null check(length(image_data)<=105000 and image_data~'^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$')
);
alter table private.salon_ratings enable row level security;
alter table private.review_dismissals enable row level security;
alter table private.salon_review_photos enable row level security;
revoke all on private.salon_ratings,private.review_dismissals,private.salon_review_photos from public,anon,authenticated;

create function private.review_photo_valid(jpeg text) returns boolean language plpgsql immutable set search_path='' as $$
declare bytes bytea;
begin
 if jpeg is null or length(jpeg)>105000 or jpeg!~'^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$' then return false;end if;
 bytes:=decode(substring(jpeg from 24),'base64');
 return octet_length(bytes)>=100 and substring(bytes from 1 for 3)=decode('ffd8ff','hex') and substring(bytes from octet_length(bytes)-1 for 2)=decode('ffd9','hex');
exception when others then return false;
end $$;
create function private.review_safe_avatar(value text) returns text language sql immutable set search_path='' as $$
 select case when private.review_photo_valid(value) then value
 when length(value)<=1000 and value ~ '^https://lhgkplxlupbmlmuaqykt[.]supabase[.]co/storage/v1/object/public/[A-Za-z0-9_./%-]+$' then value else null end
$$;
create function private.review_shop_manage(shop uuid) returns boolean language sql stable security definer set search_path='' as $$
 select private.hiring_role()='shop_owner' and exists(select 1 from public.shops s join public.organization_members m on m.organization_id=s.organization_id where s.id=shop and m.user_id=auth.uid() and m.role in ('owner','co_owner','organization_admin'))
$$;
create function private.visit_review(action text,payload jsonb default '{}'::jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); role text:=private.hiring_role(); booking uuid; shop uuid; salon_score int; barber_score int; note text; jpeg text; result jsonb; rec record;
begin
 if actor is null or role is null or not private.walkin_verified(actor,role) then raise exception 'not_authorized';end if;
 if role='customer' and action in ('pending','list','detail') then
  if action='detail' then booking:=(payload->>'appointment')::uuid;end if;
  select coalesce(jsonb_agg(to_jsonb(z) order by z.completed_at desc),'[]'::jsonb) into result from (
   select a.id appointment_id,s.name shop,b.name branch,p.display_name barber,v.name service,r.completed_at,
     sr.stars salon_stars,br.stars barber_stars,br.comment barber_comment,
     case when action in ('pending','detail') then sp.image_data end salon_photo,
     case when action in ('pending','detail') then private.review_safe_avatar(p.avatar_url) end barber_photo
   from private.checkout_receipts r join public.appointments a on a.id=r.appointment_id
   join public.profiles p on p.id=a.barber_user_id join public.shops s on s.id=r.shop_id
   join public.branches b on b.id=a.branch_id left join public.services v on v.id=a.service_id
   left join private.salon_ratings sr on sr.appointment_id=a.id
   left join private.barber_ratings br on br.appointment_id=a.id
   left join private.review_dismissals d on d.appointment_id=a.id
   left join private.salon_review_photos sp on sp.shop_id=s.id
   where a.status='completed' and a.customer_booked and a.booked_user_id=actor and r.customer_user_id=actor and r.paid>0
   and (action<>'detail' or a.id=booking)
   and (action<>'pending' or (r.completed_at>now()-interval '24 hours' and d.appointment_id is null and (sr.appointment_id is null or br.appointment_id is null)))
   order by r.completed_at desc,a.id limit case when action='list' then 100 else 1 end
  ) z;
  if action='list' then return result;else return coalesce(result->0,'null'::jsonb);end if;
 elsif role='customer' and action in ('submit','dismiss') then
  booking:=(payload->>'appointment')::uuid;
  select a.id,a.barber_user_id,r.shop_id into rec from public.appointments a join private.checkout_receipts r on r.appointment_id=a.id
   where a.id=booking and a.customer_booked and a.booked_user_id=actor and r.customer_user_id=actor and a.status='completed' and r.paid>0 for update of a;
  if not found then raise exception 'rating_unavailable';end if;
  if action='dismiss' then insert into private.review_dismissals(appointment_id) values(booking) on conflict do nothing;return '{}'::jsonb;end if;
  salon_score:=(payload->>'salon_stars')::int;barber_score:=(payload->>'barber_stars')::int;note:=btrim(coalesce(payload->>'barber_comment',''));
  if (salon_score is null and barber_score is null) or (salon_score is not null and salon_score not between 1 and 5) or (barber_score is not null and barber_score not between 1 and 5) or length(note)>500 then raise exception 'invalid_rating';end if;
  if salon_score is not null then
   insert into private.salon_ratings(appointment_id,customer_id,shop_id,stars) values(booking,actor,rec.shop_id,salon_score) on conflict do nothing;
   if not found then raise exception 'rating_unavailable';end if;
  end if;
  if barber_score is not null then
   insert into private.barber_ratings(appointment_id,customer_id,barber_id,stars,comment) values(booking,actor,rec.barber_user_id,barber_score,note) on conflict do nothing;
   if not found then raise exception 'rating_unavailable';end if;
  end if;
  -- A partial voluntary submission also stops repeated automatic prompting.
  insert into private.review_dismissals(appointment_id) values(booking) on conflict do nothing;
  return '{}'::jsonb;
 elsif action='photo_settings' and role='barber' then
  return jsonb_build_array(jsonb_build_object('id',actor,'name',(select display_name from public.profiles where id=actor),'photo',(select private.review_safe_avatar(avatar_url) from public.profiles where id=actor)));
 elsif action='photo_settings' and role='shop_owner' then
  select coalesce(jsonb_agg(to_jsonb(z) order by z.name),'[]'::jsonb) into result from (
   select s.id,s.name,sp.image_data photo,(select count(*) from private.salon_ratings sr where sr.shop_id=s.id) total,
      (select round(avg(sr.stars),1) from private.salon_ratings sr where sr.shop_id=s.id) average
   from public.shops s left join private.salon_review_photos sp on sp.shop_id=s.id where private.review_shop_manage(s.id)
  ) z;return result;
 elsif action='photo_save' and role in ('barber','shop_owner') then
  jpeg:=payload->>'photo';
  if jpeg is not null and not private.review_photo_valid(jpeg) then raise exception 'invalid_photo';end if;
  if role='barber' then
   if (payload->>'id')::uuid is distinct from actor then raise exception 'not_authorized';end if;
   update public.profiles set avatar_url=jpeg where id=actor;
  else
   shop:=(payload->>'id')::uuid;
   if not private.review_shop_manage(shop) then raise exception 'not_authorized';end if;
   if jpeg is null then delete from private.salon_review_photos where shop_id=shop;else
     insert into private.salon_review_photos(shop_id,image_data) values(shop,jpeg) on conflict(shop_id) do update set image_data=excluded.image_data;
   end if;
  end if;return '{}'::jsonb;
 else raise exception 'not_authorized';end if;
end $$;
create function public.visit_review(action text,payload jsonb default '{}'::jsonb) returns jsonb language sql security invoker set search_path='' as $$select private.visit_review(action,payload)$$;
revoke all on function private.review_photo_valid(text),private.review_safe_avatar(text),private.review_shop_manage(uuid),private.visit_review(text,jsonb),public.visit_review(text,jsonb) from public,anon,authenticated;
grant execute on function private.visit_review(text,jsonb),public.visit_review(text,jsonb) to authenticated;
