-- Branch status is a time-limited owner declaration, not inferred from booking availability.
alter table public.branches add column if not exists reception_state text not null default 'unknown'
 check (reception_state in ('unknown','walk_in','wait','appointment_only','unavailable'));
alter table public.branches add column if not exists reception_note text check (char_length(reception_note)<=140);
alter table public.branches add column if not exists reception_wait_minutes integer check (reception_wait_minutes between 1 and 240);
alter table public.branches add column if not exists reception_updated_at timestamptz;
alter table public.branches add column if not exists reception_expires_at timestamptz;

create or replace function private.branch_presence_settings()
returns table(id uuid,shop_id uuid,shop text,branch text,city text,latitude float8,longitude float8,state text,note text,wait_minutes integer,expires_at timestamptz)
language sql stable security definer set search_path='' as $$
 select b.id,s.id,s.name,b.name,b.city,b.latitude,b.longitude,
 case when b.reception_expires_at>now() then b.reception_state else 'unknown' end,
 case when b.reception_expires_at>now() then b.reception_note end,
 case when b.reception_expires_at>now() then b.reception_wait_minutes end,
 b.reception_expires_at
 from public.branches b join public.shops s on s.id=b.shop_id
 where b.is_active and private.can_reward_manage(s.id) order by s.name,b.name,b.id
$$;

create or replace function private.branch_presence_save(branch uuid,state text,note text,wait_minutes integer,valid_minutes integer,latitude float8,longitude float8)
returns void language plpgsql security definer set search_path='' as $$
declare owner_shop uuid;
begin
 select b.shop_id into owner_shop from public.branches b where b.id=branch and b.is_active;
 if not found or not private.can_reward_manage(owner_shop) then raise exception 'not_authorized';end if;
 if state is null or state not in ('unknown','walk_in','wait','appointment_only','unavailable')
 or char_length(coalesce(note,''))>140 or valid_minutes is null or valid_minutes not in (60,120,240,480,720)
 or (wait_minutes is not null and (state<>'wait' or wait_minutes not between 1 and 240))
 or (latitude is null)<>(longitude is null)
 or (latitude is not null and not (latitude between -90 and 90 and longitude between -180 and 180))
 then raise exception 'invalid_presence';end if;
 update public.branches b set reception_state=state,
 reception_note=case when state='unknown' then null else nullif(trim(note),'') end,
 reception_wait_minutes=case when state='wait' then wait_minutes else null end,
 reception_updated_at=now(),reception_expires_at=case when state='unknown' then null else now()+make_interval(mins=>valid_minutes) end,
 latitude=branch_presence_save.latitude,longitude=branch_presence_save.longitude where b.id=branch;
end $$;

-- Directory returns every listed active branch, even without slots. Anonymous visitors
-- see only opt-in public pages; authenticated customers also see in-app listings.
-- Customer location is an ephemeral query argument, never saved in application tables.
create or replace function private.salon_nearby(search text default '',origin_lat float8 default null,origin_lon float8 default null,radius_km integer default 10,page_offset integer default 0,page_size integer default 30,salon uuid default null)
returns table(shop_id uuid,branch_id uuid,shop text,branch text,city text,country text,address text,description text,
 public_page boolean,latitude float8,longitude float8,distance_km float8,state text,note text,wait_minutes integer,updated_at timestamptz,booking_available boolean)
language sql stable security definer set search_path='' as $$
 with allowed as (
 select s.id shop_id,b.id branch_id,s.name shop,b.name branch,b.city,b.country,b.address,s.description,s.public_page_enabled public_page,
 case when b.latitude between -90 and 90 and b.longitude between -180 and 180 then b.latitude end latitude,
 case when b.latitude between -90 and 90 and b.longitude between -180 and 180 then b.longitude end longitude,
 case when b.reception_expires_at>now() then b.reception_state else 'unknown' end state,
 case when b.reception_expires_at>now() and b.reception_state<>'unknown' then b.reception_note end note,
 case when b.reception_expires_at>now() and b.reception_state='wait' then b.reception_wait_minutes end wait_minutes,
 case when b.reception_expires_at>now() and b.reception_state<>'unknown' then b.reception_updated_at end updated_at,
 exists(select 1 from public.offered_times t join public.services v on v.id=t.service_id
 join public.branch_barbers bb on bb.branch_id=v.branch_id and bb.barber_user_id=t.barber_id and bb.is_active
 where v.branch_id=b.id and v.is_active and t.starts_at>now() and t.starts_at<=now()+interval '72 hours'
 and not exists(select 1 from public.appointments a where a.barber_user_id=t.barber_id and a.status in ('pending','confirmed')
 and tstzrange(a.starts_at,a.ends_at,'[)') && tstzrange(t.starts_at,t.starts_at+make_interval(mins=>v.duration_minutes),'[)'))) booking_available
 from public.shops s join public.branches b on b.shop_id=s.id and b.is_active
 where s.public_listing and (s.public_page_enabled or exists(select 1 from public.profiles p where p.id=auth.uid() and p.account_type='customer'))
 and (salon is null or s.id=salon)
 and (trim(coalesce(search,''))='' or strpos(lower(concat_ws(' ',s.name,s.description,b.name,b.city,b.country,b.address)),lower(left(trim(search),120)))>0
 or exists(select 1 from public.services v where v.branch_id=b.id and v.is_active and strpos(lower(v.name),lower(left(trim(search),120)))>0))
 ), measured as (
 select a.*,case when origin_lat between -90 and 90 and origin_lon between -180 and 180 and a.latitude is not null then
 6371.0088*2*asin(sqrt(least(1::float8,greatest(0::float8,
 power(sin(radians(a.latitude-origin_lat)/2),2)+cos(radians(origin_lat))*cos(radians(a.latitude))*power(sin(radians(a.longitude-origin_lon)/2),2)))))
 end distance_km
 from allowed a
 )
 select m.shop_id,m.branch_id,m.shop,m.branch,m.city,m.country,m.address,m.description,m.public_page,m.latitude,m.longitude,m.distance_km,
 m.state,m.note,m.wait_minutes,m.updated_at,m.booking_available from measured m
 where m.distance_km is null or m.distance_km<=least(greatest(coalesce(radius_km,10),1),50)
 order by m.distance_km nulls last,m.shop,m.branch,m.branch_id
 limit least(greatest(coalesce(page_size,30),1),60) offset greatest(coalesce(page_offset,0),0)
$$;
create or replace function private.salon_scoped_slots(salon uuid,branch_id uuid default null)
returns table(id uuid,starts_at timestamptz,shop text,branch text,city text,service text,barber text,price numeric,currency text)
language sql stable security definer set search_path='' as $$
 select o.* from private.mobile_open_times() o join public.offered_times t on t.id=o.id
 join public.services v on v.id=t.service_id join public.branches b on b.id=v.branch_id
 where b.shop_id=salon and ($2 is null or b.id=$2)
 and exists(select 1 from public.profiles p where p.id=auth.uid() and p.account_type='customer')
 order by o.starts_at,o.id
$$;
create or replace function public.branch_presence_settings()
returns table(id uuid,shop_id uuid,shop text,branch text,city text,latitude float8,longitude float8,state text,note text,wait_minutes integer,expires_at timestamptz)
language sql stable security invoker set search_path='' as $$select * from private.branch_presence_settings()$$;
create or replace function public.branch_presence_save(branch uuid,state text,note text,wait_minutes integer,valid_minutes integer,latitude float8,longitude float8)
returns void language sql security invoker set search_path='' as $$select private.branch_presence_save(branch,state,note,wait_minutes,valid_minutes,latitude,longitude)$$;
create or replace function public.salon_nearby(search text default '',origin_lat float8 default null,origin_lon float8 default null,radius_km integer default 10,page_offset integer default 0,page_size integer default 30,salon uuid default null)
returns table(shop_id uuid,branch_id uuid,shop text,branch text,city text,country text,address text,description text,
 public_page boolean,latitude float8,longitude float8,distance_km float8,state text,note text,wait_minutes integer,updated_at timestamptz,booking_available boolean)
language sql stable security invoker set search_path='' as $$select * from private.salon_nearby(search,origin_lat,origin_lon,radius_km,page_offset,page_size,salon)$$;
create or replace function public.salon_scoped_slots(salon uuid,branch_id uuid default null)
returns table(id uuid,starts_at timestamptz,shop text,branch text,city text,service text,barber text,price numeric,currency text)
language sql stable security invoker set search_path='' as $$select * from private.salon_scoped_slots(salon,branch_id)$$;

revoke all on function private.branch_presence_settings(),private.branch_presence_save(uuid,text,text,integer,integer,float8,float8),private.salon_nearby(text,float8,float8,integer,integer,integer,uuid),private.salon_scoped_slots(uuid,uuid) from public,anon,authenticated;
revoke all on function public.branch_presence_settings(),public.branch_presence_save(uuid,text,text,integer,integer,float8,float8),public.salon_nearby(text,float8,float8,integer,integer,integer,uuid),public.salon_scoped_slots(uuid,uuid) from public,anon,authenticated;
grant execute on function private.branch_presence_settings(),private.branch_presence_save(uuid,text,text,integer,integer,float8,float8),private.salon_scoped_slots(uuid,uuid),public.branch_presence_settings(),public.branch_presence_save(uuid,text,text,integer,integer,float8,float8),public.salon_scoped_slots(uuid,uuid) to authenticated;
grant execute on function private.salon_nearby(text,float8,float8,integer,integer,integer,uuid),public.salon_nearby(text,float8,float8,integer,integer,integer,uuid) to anon,authenticated;

-- Add branch ID and live reception status to existing QR landing pages.
create or replace function private.salon_page(shop uuid)
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('id',s.id,'name',s.name,'description',s.description,
 'branches',(select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'name',b.name,'city',b.city,'country',b.country,'address',b.address,
 'state',case when b.reception_expires_at>now() then b.reception_state else 'unknown' end,
 'note',case when b.reception_expires_at>now() and b.reception_state<>'unknown' then b.reception_note end,
 'wait_minutes',case when b.reception_expires_at>now() and b.reception_state='wait' then b.reception_wait_minutes end,
 'updated_at',case when b.reception_expires_at>now() and b.reception_state<>'unknown' then b.reception_updated_at end,
 'services',(select coalesce(jsonb_agg(jsonb_build_object('name',v.name,'price',v.price,'currency',trim(v.currency),'duration',v.duration_minutes) order by v.name,v.id),'[]'::jsonb)
 from public.services v where v.branch_id=b.id and v.is_active)) order by b.is_primary desc,b.name,b.id),'[]'::jsonb) from public.branches b where b.shop_id=s.id and b.is_active),
 'rewards',(select coalesce(jsonb_agg(jsonb_build_object('currency',r.currency,'kind',r.reward_kind,'value',r.value,'visits',r.every_visits,'days',r.valid_days,'min_total',r.min_invoice,'service',v.name) order by r.currency),'[]'::jsonb)
 from private.reward_programs r left join public.services v on v.id=r.gift_service_id
 left join public.branches gb on gb.id=v.branch_id
 where r.shop_id=s.id and r.enabled
 and (r.reward_kind in ('fixed','percent') or (r.reward_kind='service' and v.is_active and gb.is_active and gb.shop_id=s.id)))) 
 from public.shops s where s.id=shop and s.public_page_enabled and s.public_listing
 and exists(select 1 from public.branches b where b.shop_id=s.id and b.is_active)
$$;
