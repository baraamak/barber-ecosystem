-- Trial campaigns: discounts on the booked service, with immutable quoted prices and receipt attribution.
create table private.booking_offers (
 id uuid primary key default gen_random_uuid(),
 branch_id uuid not null references public.branches(id) on delete cascade,
 kind text not null check(kind in ('first_visit','return_20','return_30','quiet_hours')),
 percent integer not null check(percent between 5 and 50),
 starts_at timestamptz not null default now(),
 ends_at timestamptz not null,
 stopped_at timestamptz,
 start_hour int, end_hour int, time_zone text,
 check(ends_at>starts_at),
 check ((kind='quiet_hours' and start_hour is not null and end_hour is not null and time_zone is not null and start_hour>=0 and end_hour<=24 and start_hour<end_hour)
 or (kind<>'quiet_hours' and start_hour is null and end_hour is null and time_zone is null))
);
create index booking_offers_branch on private.booking_offers(branch_id,ends_at);
alter table private.booking_offers enable row level security;
revoke all on private.booking_offers from public,anon,authenticated;
create table private.booking_offer_uses (
 appointment_id uuid primary key references public.appointments(id) on delete cascade,
 offer_id uuid not null references private.booking_offers(id) on delete cascade,
 regular_price numeric not null check(regular_price>0),
 offer_price numeric not null check(offer_price>0 and offer_price<regular_price)
);
create index booking_offer_uses_offer on private.booking_offer_uses(offer_id);
alter table private.booking_offer_uses enable row level security;
revoke all on private.booking_offer_uses from public,anon,authenticated;
create table private.marketing_preferences (
 user_id uuid primary key references auth.users(id) on delete cascade,
 in_app boolean not null default false
);
alter table private.marketing_preferences enable row level security;
revoke all on private.marketing_preferences from public,anon,authenticated;

-- Internal eligibility only; the caller supplying the actor must have already authenticated.
create function private.booking_offer_choice(branch uuid,at_time timestamptz,regular numeric,actor uuid)
returns table(offer_id uuid,kind text,percent int,offer_price numeric)
language sql stable security definer set search_path='' as $$
 with history as (
 select max(r.completed_at) last_paid from private.checkout_receipts r
 join public.branches b on b.shop_id=r.shop_id where b.id=branch and r.customer_user_id=actor and r.paid>0
 )
 select c.id,c.kind,c.percent,round(regular*(100-c.percent)/100,2)
 from private.booking_offers c cross join history h
 join public.branches b on b.id=branch join public.shops s on s.id=b.shop_id
 where c.branch_id=branch and b.is_active and s.public_listing
 and actor is not null and regular>0 and regular::text not in ('NaN','Infinity','-Infinity')
 and round(regular*(100-c.percent)/100,2)>0 and round(regular*(100-c.percent)/100,2)<regular
 and c.stopped_at is null and c.starts_at<=now() and c.ends_at>now() and at_time>=c.starts_at and at_time<c.ends_at
 and case c.kind when 'first_visit' then h.last_paid is null
 when 'return_20' then h.last_paid<=now()-interval '20 days'
 when 'return_30' then h.last_paid<=now()-interval '30 days'
 when 'quiet_hours' then extract(hour from at_time at time zone c.time_zone)>=c.start_hour and extract(hour from at_time at time zone c.time_zone)<c.end_hour
 else false end
 order by c.percent desc,c.starts_at,c.id limit 1
$$;
revoke all on function private.booking_offer_choice(uuid,timestamptz,numeric,uuid) from public,anon,authenticated;

create function private.booking_offer_settings()
returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'branches',coalesce((select jsonb_agg(jsonb_build_object('id',b.id,'shop',s.name,'branch',b.name,'eligible',s.public_listing) order by s.name,b.name)
 from public.branches b join public.shops s on s.id=b.shop_id where b.is_active and private.can_reward_manage(s.id)),'[]'::jsonb),
 'campaigns',coalesce((select jsonb_agg(to_jsonb(q) order by q.starts_at desc,q.id) from (
 select c.id,c.branch_id,s.name shop,b.name branch,c.kind,c.percent,c.starts_at,c.ends_at,c.start_hour,c.end_hour,c.time_zone,
 case when c.stopped_at is not null then 'stopped' when c.ends_at<=now() then 'expired' when not(b.is_active and s.public_listing) then 'ineligible' else 'active' end state,
 (select count(*) from private.booking_offer_uses u where u.offer_id=c.id) bookings,
 (select count(*) from private.booking_offer_uses u join private.checkout_receipts r on r.appointment_id=u.appointment_id
 join public.appointments a on a.id=u.appointment_id where u.offer_id=c.id and a.status='completed' and r.paid>0) completed,
 (select count(*) from private.booking_offer_uses u join public.appointments a on a.id=u.appointment_id where u.offer_id=c.id and a.status='cancelled') cancelled
 from private.booking_offers c join public.branches b on b.id=c.branch_id join public.shops s on s.id=b.shop_id
 where private.can_reward_manage(s.id) order by c.starts_at desc,c.id limit 100) q),'[]'::jsonb))
$$;
create function private.booking_offer_start(branch uuid,kind text,percent int,days int,start_hour int default null,end_hour int default null,time_zone text default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare b public.branches%rowtype; result uuid;
begin
 select * into b from public.branches where id=branch for update;
 if not found or not private.can_reward_manage(b.shop_id) then raise exception 'not_authorized';end if;
 if not b.is_active or not exists(select 1 from public.shops s where s.id=b.shop_id and s.public_listing) then raise exception 'branch_not_ready';end if;
 if kind is null or kind not in ('first_visit','return_20','return_30','quiet_hours') or percent is null or percent not between 5 and 50 or days is null or days not in (1,7,30)
 or (kind='quiet_hours' and (start_hour is null or end_hour is null or start_hour<0 or end_hour>24 or start_hour>=end_hour or time_zone is null or not exists(select 1 from pg_timezone_names n where n.name=time_zone)))
 or (kind<>'quiet_hours' and (start_hour is not null or end_hour is not null or time_zone is not null)) then raise exception 'invalid_offer_campaign';end if;
 if exists(select 1 from private.booking_offers c where c.branch_id=branch and c.kind=booking_offer_start.kind and c.stopped_at is null and c.ends_at>now()) then raise exception 'campaign_exists';end if;
 insert into private.booking_offers(branch_id,kind,percent,ends_at,start_hour,end_hour,time_zone)
 values(branch,kind,percent,now()+make_interval(hours=>days*24),start_hour,end_hour,time_zone) returning id into result;
 return result;
end $$;
create function private.booking_offer_stop(campaign uuid)
returns void language plpgsql security definer set search_path='' as $$
begin
 update private.booking_offers c set stopped_at=coalesce(c.stopped_at,now())
 from public.branches b where b.id=c.branch_id and c.id=campaign and private.can_reward_manage(b.shop_id);
 if not found then raise exception 'not_authorized';end if;
end $$;
create function private.customer_offer_slots(salon uuid default null,branch_id uuid default null)
returns table(id uuid,starts_at timestamptz,shop text,branch text,city text,service text,barber text,price numeric,currency text,regular_price numeric,offer_id uuid,offer_kind text,offer_percent int)
language sql stable security definer set search_path='' as $$
 select o.id,o.starts_at,o.shop,o.branch,o.city,o.service,o.barber,coalesce(c.offer_price,o.price),o.currency,o.price,c.offer_id,c.kind,c.percent
 from private.mobile_open_times() o join public.offered_times t on t.id=o.id
 join public.services v on v.id=t.service_id join public.branches b on b.id=v.branch_id
 left join lateral private.booking_offer_choice(b.id,o.starts_at,o.price,auth.uid()) c on true
 where ($1 is null or b.shop_id=$1) and ($2 is null or b.id=$2)
 and exists(select 1 from public.profiles p where p.id=auth.uid() and p.account_type='customer')
 order by o.starts_at,o.id
$$;
-- For local sponsored campaigns, use only a recorded recent click on the booked branch.
alter table private.local_ad_daily_events add column clicked_at timestamptz;
create table private.local_ad_bookings (
 appointment_id uuid primary key references public.appointments(id) on delete cascade,
 ad_id uuid not null references private.local_ads(id) on delete cascade
);
create index local_ad_bookings_ad on private.local_ad_bookings(ad_id);
alter table private.local_ad_bookings enable row level security;
revoke all on private.local_ad_bookings from public,anon,authenticated;
create or replace function private.local_ad_click(campaign uuid,viewer uuid)
returns void language sql security definer set search_path='' as $$
 update private.local_ad_daily_events e set clicked=true,clicked_at=now()
 where e.ad_id=campaign and e.day=(now() at time zone 'UTC')::date
 and e.viewer_hash=sha256(convert_to(campaign::text||e.day::text||viewer::text,'UTF8'))
$$;

create function private.mobile_book_with_offer(slot uuid,expected_price numeric,offer uuid default null,ad_campaign uuid default null,ad_viewer uuid default null)
returns void language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); chosen record; c record; booked record; service_price numeric;
begin
 perform 1 from public.profiles where id=actor and account_type='customer' for update;
 if not found then raise exception 'customer_required';end if;
 select t.id,t.starts_at,t.barber_id,t.service_id,v.branch_id,v.price into chosen
 from public.offered_times t join public.services v on v.id=t.service_id where t.id=slot for update of t for share of v;
 if not found then raise exception 'slot_taken';end if;
 select * into c from private.booking_offer_choice(chosen.branch_id,chosen.starts_at,chosen.price,actor);
 if c.offer_id is distinct from offer or coalesce(c.offer_price,chosen.price) is distinct from expected_price then raise exception 'offer_quote_changed';end if;
 if offer is not null then
  perform 1 from private.booking_offers a where a.id=offer and a.stopped_at is null and a.ends_at>now() for share;
  if not found then raise exception 'offer_quote_changed';end if;
  select * into c from private.booking_offer_choice(chosen.branch_id,chosen.starts_at,chosen.price,actor);
  if c.offer_id is distinct from offer or c.offer_price is distinct from expected_price then raise exception 'offer_quote_changed';end if;
 end if;
 -- Preserve all existing booking and conflict checks. No client-controlled prices or attribution.
 perform private.mobile_book(slot);
 select a.id,a.price_at_booking into booked from public.appointments a
 where a.booked_user_id=actor and a.customer_booked and a.branch_id=chosen.branch_id and a.service_id=chosen.service_id
 and a.barber_user_id=chosen.barber_id and a.starts_at=chosen.starts_at and a.status='confirmed';
 if not found or booked.price_at_booking is distinct from chosen.price then raise exception 'offer_quote_changed';end if;
 if offer is not null then
 insert into private.booking_offer_uses(appointment_id,offer_id,regular_price,offer_price) values(booked.id,offer,chosen.price,expected_price);
 end if;
 if ad_campaign is not null and ad_viewer is not null and exists(
 select 1 from private.local_ads a join private.local_ad_daily_events e on e.ad_id=a.id
 where a.id=ad_campaign and a.branch_id=chosen.branch_id and e.clicked and e.clicked_at>=now()-interval '24 hours'
 and e.day in ((now() at time zone 'UTC')::date,(now() at time zone 'UTC')::date-1)
 and e.viewer_hash=sha256(convert_to(ad_campaign::text||e.day::text||ad_viewer::text,'UTF8'))
 ) then insert into private.local_ad_bookings(appointment_id,ad_id) values(booked.id,ad_campaign);end if;
end $$;
create function private.marketing_preference(enabled boolean default null)
returns boolean language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); result boolean;
begin
 if not exists(select 1 from public.profiles p where p.id=actor and p.account_type='customer') then raise exception 'customer_required';end if;
 if enabled is not null then insert into private.marketing_preferences(user_id,in_app) values(actor,enabled)
 on conflict(user_id) do update set in_app=excluded.in_app;end if;
 select in_app into result from private.marketing_preferences where user_id=actor;
 return coalesce(result,false);
end $$;

create function public.booking_offer_settings() returns jsonb language sql stable security invoker set search_path='' as $$select private.booking_offer_settings()$$;
create function public.booking_offer_start(branch uuid,kind text,percent int,days int,start_hour int default null,end_hour int default null,time_zone text default null) returns uuid language sql security invoker set search_path='' as $$select private.booking_offer_start(branch,kind,percent,days,start_hour,end_hour,time_zone)$$;
create function public.booking_offer_stop(campaign uuid) returns void language sql security invoker set search_path='' as $$select private.booking_offer_stop(campaign)$$;
create function public.customer_offer_slots(salon uuid default null,branch_id uuid default null)
returns table(id uuid,starts_at timestamptz,shop text,branch text,city text,service text,barber text,price numeric,currency text,regular_price numeric,offer_id uuid,offer_kind text,offer_percent int)
language sql stable security invoker set search_path='' as $$select * from private.customer_offer_slots(salon,branch_id)$$;
create function public.mobile_book_with_offer(slot uuid,expected_price numeric,offer uuid default null,ad_campaign uuid default null,ad_viewer uuid default null) returns void language sql security invoker set search_path='' as $$select private.mobile_book_with_offer(slot,expected_price,offer,ad_campaign,ad_viewer)$$;
create function public.marketing_preference(enabled boolean default null) returns boolean language sql security invoker set search_path='' as $$select private.marketing_preference(enabled)$$;
revoke all on function private.booking_offer_settings(),private.booking_offer_start(uuid,text,int,int,int,int,text),private.booking_offer_stop(uuid),private.customer_offer_slots(uuid,uuid),private.mobile_book_with_offer(uuid,numeric,uuid,uuid,uuid),private.marketing_preference(boolean),public.booking_offer_settings(),public.booking_offer_start(uuid,text,int,int,int,int,text),public.booking_offer_stop(uuid),public.customer_offer_slots(uuid,uuid),public.mobile_book_with_offer(uuid,numeric,uuid,uuid,uuid),public.marketing_preference(boolean) from public,anon,authenticated;
grant execute on function private.booking_offer_settings(),private.booking_offer_start(uuid,text,int,int,int,int,text),private.booking_offer_stop(uuid),private.customer_offer_slots(uuid,uuid),private.mobile_book_with_offer(uuid,numeric,uuid,uuid,uuid),private.marketing_preference(boolean),public.booking_offer_settings(),public.booking_offer_start(uuid,text,int,int,int,int,text),public.booking_offer_stop(uuid),public.customer_offer_slots(uuid,uuid),public.mobile_book_with_offer(uuid,numeric,uuid,uuid,uuid),public.marketing_preference(boolean) to authenticated;
CREATE OR REPLACE FUNCTION private.checkout_quote_v2(booking uuid, extras uuid[], redeem_service boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE a public.appointments; salon uuid; salon_name text; gross numeric; base numeric; regular_base numeric; promotion_saving numeric:=0; curr text; gift private.reward_credits; discount numeric:=0; actual_id uuid; applied_value numeric:=0; complimentary jsonb; offer jsonb; first_blocked jsonb; chosen jsonb; choice_service public.services; min_required numeric; gift_available boolean; selected_count integer; extra_total numeric; extra_rows jsonb; options jsonb;
BEGIN
 IF NOT private.can_checkout(booking) THEN RAISE EXCEPTION 'forbidden'; END IF;
 SELECT * INTO a FROM public.appointments WHERE id=booking;
 IF NOT FOUND OR a.status NOT IN ('confirmed','pending') THEN RAISE EXCEPTION 'booking_unavailable'; END IF;
 IF a.starts_at>now() THEN RAISE EXCEPTION 'checkout_too_early'; END IF;
 SELECT b.shop_id,s.name INTO salon,salon_name FROM public.branches b JOIN public.shops s ON s.id=b.shop_id WHERE b.id=a.branch_id;
 base:=a.price_at_booking; curr:=a.booking_currency;
 IF base IS NULL THEN SELECT price,trim(currency) INTO base,curr FROM public.services WHERE id=a.service_id AND branch_id=a.branch_id; END IF;
 IF base IS NULL OR curr IS NULL OR base<0 OR base::text IN ('NaN','Infinity','-Infinity') THEN RAISE EXCEPTION 'missing_booking_price'; END IF;
 regular_base:=base;
 SELECT u.offer_price INTO base FROM private.booking_offer_uses u WHERE u.appointment_id=booking;
 IF NOT FOUND THEN base:=regular_base; END IF;
 promotion_saving:=regular_base-base;
 extras:=coalesce(extras,ARRAY[]::uuid[]);
 IF cardinality(extras)>20 OR array_position(extras,NULL) IS NOT NULL OR cardinality(extras)<>(SELECT count(DISTINCT x) FROM unnest(extras) x) OR a.service_id=ANY(extras) THEN RAISE EXCEPTION 'invalid_paid_extras'; END IF;
 SELECT count(*),coalesce(sum(s.price),0),coalesce(jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'price',s.price) ORDER BY s.name,s.id),'[]'::jsonb)
 INTO selected_count,extra_total,extra_rows FROM public.services s WHERE s.id=ANY(extras) AND s.branch_id=a.branch_id AND s.is_active AND s.currency::text=curr AND s.price>0 AND s.price::text NOT IN ('NaN','Infinity','-Infinity');
 IF selected_count<>cardinality(extras) THEN RAISE EXCEPTION 'invalid_paid_extras'; END IF;
 gross:=base+extra_total;
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'price',s.price) ORDER BY s.name,s.id),'[]'::jsonb) INTO options FROM public.services s WHERE s.branch_id=a.branch_id AND s.id IS DISTINCT FROM a.service_id AND s.is_active AND s.currency::text=curr AND s.price>0 AND s.price::text NOT IN ('NaN','Infinity','-Infinity');
 IF a.customer_booked AND a.booked_user_id IS NOT NULL THEN
  FOR gift IN SELECT * FROM private.reward_credits c WHERE c.shop_id=salon AND c.customer_user_id=a.booked_user_id AND c.currency=curr AND c.remaining>0 AND c.expires_at>now() ORDER BY c.expires_at,c.id LOOP
   choice_service:=NULL; min_required:=greatest(gift.min_invoice,gift.amount);
   IF gift.gift_kind='service' THEN
    SELECT s.* INTO choice_service FROM public.services s WHERE s.branch_id=a.branch_id AND s.is_active AND s.currency::text=curr AND lower(btrim(s.name))=lower(btrim(gift.gift_service_name)) AND s.id IS DISTINCT FROM a.service_id AND NOT(s.id=ANY(extras)) AND s.price>0 AND s.price::text NOT IN ('NaN','Infinity','-Infinity') ORDER BY s.price,s.id LIMIT 1;
    min_required:=greatest(min_required,coalesce(choice_service.price,0));
   END IF;
   gift_available:=gross>min_required AND (gift.gift_kind='cash' OR choice_service.id IS NOT NULL);
   chosen:=jsonb_build_object('id',gift.id,'kind',gift.gift_kind,'name',gift.gift_service_name,'amount',gift.remaining,'min_invoice',gift.min_invoice,'required_gross',min_required,'eligible',gift_available,'reason',CASE WHEN gift.gift_kind='service' AND choice_service.id IS NULL THEN 'service_unavailable' WHEN gross<=min_required THEN 'invoice_too_low' ELSE NULL END);
   IF first_blocked IS NULL THEN first_blocked:=chosen; END IF;
   IF gift_available THEN
    offer:=chosen;
    IF gift.gift_kind='cash' THEN discount:=gift.remaining; actual_id:=gift.id; applied_value:=discount;
    ELSIF coalesce(redeem_service,false) THEN actual_id:=gift.id; applied_value:=choice_service.price; complimentary:=jsonb_build_object('id',choice_service.id,'name',choice_service.name,'price',choice_service.price); END IF;
    EXIT;
   END IF;
  END LOOP;
 END IF;
 RETURN jsonb_build_object('regular_base',regular_base,'promotion_discount',promotion_saving,'base',base,'gross',gross,'discount',discount,'due',gross-discount,'currency',curr,'shop',salon_name,'shop_id',salon,'gift_id',actual_id,'gift_value',applied_value,'gift_offer',coalesce(offer,first_blocked),'complimentary_service',complimentary,'extras',extra_rows,'extra_options',options,'customer_booked',a.customer_booked);
END $function$;


create or replace function private.local_ad_settings()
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
 (select count(*) from private.local_ad_daily_events e where e.ad_id=a.id and e.clicked) clicks,
 (select count(*) from private.local_ad_bookings lb where lb.ad_id=a.id) bookings,
 (select count(*) from private.local_ad_bookings lb join private.checkout_receipts r on r.appointment_id=lb.appointment_id join public.appointments ap on ap.id=lb.appointment_id where lb.ad_id=a.id and ap.status='completed' and r.paid>0) completed
 from private.local_ads a join public.branches b on b.id=a.branch_id join public.shops s on s.id=b.shop_id
 where private.can_reward_manage(s.id) order by a.starts_at desc,a.id limit 100) q),'[]'::jsonb))
$$;

