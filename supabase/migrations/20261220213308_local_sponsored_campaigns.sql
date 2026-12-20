-- Shared match and geo rules for organic and sponsored listings.
create or replace function private.salon_search_rows(search text default '',origin_lat float8 default null,origin_lon float8 default null,radius_km integer default 10,salon uuid default null)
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

$$;
create or replace function private.salon_nearby(search text default '',origin_lat float8 default null,origin_lon float8 default null,radius_km integer default 10,page_offset integer default 0,page_size integer default 30,salon uuid default null)
returns table(shop_id uuid,branch_id uuid,shop text,branch text,city text,country text,address text,description text,
 public_page boolean,latitude float8,longitude float8,distance_km float8,state text,note text,wait_minutes integer,updated_at timestamptz,booking_available boolean)
language sql stable security definer set search_path='' as $$
 select * from private.salon_search_rows(search,origin_lat,origin_lon,radius_km,salon) r
 order by r.distance_km nulls last,r.shop,r.branch,r.branch_id
 limit least(greatest(coalesce(page_size,30),1),60) offset greatest(coalesce(page_offset,0),0)
$$;
revoke all on function private.salon_search_rows(text,float8,float8,integer,uuid) from public,anon,authenticated;

-- Trial only: no payment, balance or real currency ledger.
create table private.local_ads (
 id uuid primary key default gen_random_uuid(),
 branch_id uuid not null references public.branches(id) on delete cascade,
 kind text not null check (kind in ('placement','rewards')),
 radius_km integer not null check (radius_km in (1,2,3,5,10)),
 starts_at timestamptz not null default now(),
 ends_at timestamptz not null,
 stopped_at timestamptz,
 check (ends_at>starts_at)
);
create index local_ads_branch on private.local_ads(branch_id,ends_at);
alter table private.local_ads enable row level security;
revoke all on private.local_ads from public,anon,authenticated;
create table private.local_ad_daily_events (
 ad_id uuid not null references private.local_ads(id) on delete cascade,
 day date not null,
 viewer_hash bytea not null,
 clicked boolean not null default false,
 primary key(ad_id,day,viewer_hash)
);
alter table private.local_ad_daily_events enable row level security;
revoke all on private.local_ad_daily_events from public,anon,authenticated;

create function private.local_ad_settings()
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'branches',coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'shop',s.name,'branch',b.name,'city',b.city,
 'eligible',s.public_listing and s.public_page_enabled and coalesce(b.latitude between -90 and 90 and b.longitude between -180 and 180,false),
 'reward_ready',coalesce(jsonb_array_length(private.salon_page(s.id)->'rewards')>0,false)) order by s.name,b.name,b.id)
 from public.branches b join public.shops s on s.id=b.shop_id where b.is_active and private.can_reward_manage(s.id)),'[]'::jsonb),
 'campaigns',coalesce((select jsonb_agg(to_jsonb(q) order by q.starts_at desc,q.id) from (
 select a.id,a.branch_id,s.name shop,b.name branch,a.kind,a.radius_km,a.starts_at,a.ends_at,
 case when a.stopped_at is not null then 'stopped' when a.ends_at<=now() then 'expired'
 when not (b.is_active and s.public_listing and s.public_page_enabled and coalesce(b.latitude between -90 and 90 and b.longitude between -180 and 180,false)) or
 (a.kind='rewards' and not coalesce(jsonb_array_length(private.salon_page(s.id)->'rewards')>0,false)) then 'ineligible'
 else 'active' end state,
 (select count(*) from private.local_ad_daily_events e where e.ad_id=a.id) impressions,
 (select count(*) from private.local_ad_daily_events e where e.ad_id=a.id and e.clicked) clicks
 from private.local_ads a join public.branches b on b.id=a.branch_id join public.shops s on s.id=b.shop_id
 where private.can_reward_manage(s.id) order by a.starts_at desc,a.id limit 100) q),'[]'::jsonb))
$$;

create function private.local_ad_start(branch uuid,kind text,radius_km integer,days integer)
returns uuid language plpgsql security definer set search_path='' as $$
declare b public.branches%rowtype; s public.shops%rowtype; result uuid;
begin
 select * into b from public.branches where id=branch for update;
 if not found or not private.can_reward_manage(b.shop_id) then raise exception 'not_authorized';end if;
 select * into s from public.shops where id=b.shop_id;
 if not (b.is_active and s.public_listing and s.public_page_enabled and coalesce(b.latitude between -90 and 90 and b.longitude between -180 and 180,false))
 then raise exception 'branch_not_ready';end if;
 if kind is null or kind not in ('placement','rewards') or radius_km is null or radius_km not in (1,2,3,5,10) or days is null or days not in (1,7,30)
 then raise exception 'invalid_campaign';end if;
 if kind='rewards' and not coalesce(jsonb_array_length(private.salon_page(s.id)->'rewards')>0,false) then raise exception 'reward_required';end if;
 if exists(select 1 from private.local_ads a where a.branch_id=branch and a.stopped_at is null and a.ends_at>now()) then raise exception 'campaign_exists';end if;
 insert into private.local_ads(branch_id,kind,radius_km,ends_at) values(branch,kind,radius_km,now()+make_interval(hours=>24*days)) returning id into result;
 return result;
end $$;
create function private.local_ad_stop(campaign uuid)
returns void language plpgsql security definer set search_path='' as $$
begin
 update private.local_ads a set stopped_at=coalesce(a.stopped_at,now())
 from public.branches b where a.id=campaign and a.branch_id=b.id and private.can_reward_manage(b.shop_id);
 if not found then raise exception 'not_authorized';end if;
end $$;

-- One distinct shop per sponsored block, maximum three. Rotate per search session/hour.
-- The viewer key is random, hashed separately for each campaign/day, not tied to any account or GPS.
create function private.local_ad_search(search text,origin_lat float8,origin_lon float8,radius_km integer,viewer uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare payload jsonb; ad uuid; today date:=(now() at time zone 'UTC')::date;
begin
 if viewer is null or origin_lat is null or origin_lon is null or not (origin_lat between -90 and 90 and origin_lon between -180 and 180) then return '[]'::jsonb;end if;
 with candidates as (
 select r.*,a.id campaign_id,a.kind,
 case when a.kind='rewards' then private.salon_page(r.shop_id)->'rewards' else '[]'::jsonb end promotion,
 md5(a.id::text||viewer::text||date_trunc('hour',now())::text) rotation
 from private.salon_search_rows(search,origin_lat,origin_lon,radius_km,null) r
 join private.local_ads a on a.branch_id=r.branch_id
 where r.public_page and r.distance_km is not null and r.distance_km<=a.radius_km
 and a.stopped_at is null and a.starts_at<=now() and a.ends_at>now()
 ), eligible as (
 select distinct on(shop_id) * from candidates
 where kind='placement' or jsonb_array_length(promotion)>0
 order by shop_id,rotation,campaign_id
 ), chosen as (
 select * from eligible order by rotation,campaign_id limit 3
 )
 select coalesce(jsonb_agg(to_jsonb(chosen)-'rotation' order by rotation,campaign_id),'[]'::jsonb) into payload from chosen;
 for ad in select (j->>'campaign_id')::uuid from jsonb_array_elements(payload) j loop
 insert into private.local_ad_daily_events(ad_id,day,viewer_hash)
 values(ad,today,sha256(convert_to(ad::text||today::text||viewer::text,'UTF8'))) on conflict do nothing;
 end loop;
 return payload;
end $$;
create function private.local_ad_click(campaign uuid,viewer uuid)
returns void language sql security definer set search_path='' as $$
 update private.local_ad_daily_events e set clicked=true
 where e.ad_id=campaign and e.day=(now() at time zone 'UTC')::date
 and e.viewer_hash=sha256(convert_to(campaign::text||e.day::text||viewer::text,'UTF8'))
$$;

create function public.local_ad_settings() returns jsonb language sql stable security invoker set search_path='' as $$select private.local_ad_settings()$$;
create function public.local_ad_start(branch uuid,kind text,radius_km integer,days integer) returns uuid language sql security invoker set search_path='' as $$select private.local_ad_start(branch,kind,radius_km,days)$$;
create function public.local_ad_stop(campaign uuid) returns void language sql security invoker set search_path='' as $$select private.local_ad_stop(campaign)$$;
create function public.local_ad_search(search text,origin_lat float8,origin_lon float8,radius_km integer,viewer uuid) returns jsonb language sql security invoker set search_path='' as $$select private.local_ad_search(search,origin_lat,origin_lon,radius_km,viewer)$$;
create function public.local_ad_click(campaign uuid,viewer uuid) returns void language sql security invoker set search_path='' as $$select private.local_ad_click(campaign,viewer)$$;
revoke all on function private.local_ad_settings(),private.local_ad_start(uuid,text,integer,integer),private.local_ad_stop(uuid),private.local_ad_search(text,float8,float8,integer,uuid),private.local_ad_click(uuid,uuid),public.local_ad_settings(),public.local_ad_start(uuid,text,integer,integer),public.local_ad_stop(uuid),public.local_ad_search(text,float8,float8,integer,uuid),public.local_ad_click(uuid,uuid) from public,anon,authenticated;
grant execute on function private.local_ad_settings(),private.local_ad_start(uuid,text,integer,integer),private.local_ad_stop(uuid),public.local_ad_settings(),public.local_ad_start(uuid,text,integer,integer),public.local_ad_stop(uuid) to authenticated;
grant execute on function private.local_ad_search(text,float8,float8,integer,uuid),private.local_ad_click(uuid,uuid),public.local_ad_search(text,float8,float8,integer,uuid),public.local_ad_click(uuid,uuid) to anon,authenticated;
