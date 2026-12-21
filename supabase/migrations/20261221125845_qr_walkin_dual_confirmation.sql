-- QR in-person visits share the existing appointment, checkout, receipt and gift ledgers.
-- A QR link is a public navigation link, not proof of payment or physical presence.
create table private.walkin_visits(
 appointment_id uuid primary key references public.appointments(id) on delete cascade,
 barber_user_id uuid references auth.users(id) on delete set null,
 state text not null default 'open' check(state in ('open','awaiting','declined','done')),
 invoice_token uuid, invoice jsonb, extra_services uuid[], redeem_service boolean,
 submitted_at timestamptz, confirmed_at timestamptz, created_at timestamptz not null default now()
);
alter table private.walkin_visits enable row level security;
revoke all on private.walkin_visits from public,anon,authenticated;

create function private.walkin_verified(actor uuid,expected_role text) returns boolean language sql stable security definer set search_path='' as $$
 select actor is not null and exists(select 1 from public.profiles p join auth.users u on u.id=p.id
 where p.id=actor and p.account_type::text=expected_role and u.email_confirmed_at is not null and (u.banned_until is null or u.banned_until<=now()))
$$;
revoke all on function private.walkin_verified(uuid,text) from public,anon,authenticated;
create function private.walkin_options(shop uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select case when not private.walkin_verified(auth.uid(),'customer') then null else
 (select jsonb_build_object('id',s.id,'name',s.name,'branches',coalesce((
 select jsonb_agg(jsonb_build_object('id',b.id,'name',b.name,'address',b.address,'city',b.city,
 'services',coalesce((select jsonb_agg(jsonb_build_object('id',v.id,'name',v.name,'price',v.price,'currency',trim(v.currency),'duration',v.duration_minutes) order by v.name,v.id) from public.services v where v.branch_id=b.id and v.is_active and v.price>0 and v.price<=1000000 and v.duration_minutes between 1 and 480),'[]'::jsonb),
 'barbers',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.display_name) order by p.display_name,p.id) from public.branch_barbers bb join public.profiles p on p.id=bb.barber_user_id where bb.branch_id=b.id and bb.is_active and private.walkin_verified(p.id,'barber')),'[]'::jsonb)) order by b.name,b.id)
 from public.branches b where b.shop_id=s.id and b.is_active),'[]'::jsonb))
 from public.shops s where s.id=shop and s.public_page_enabled and s.public_listing and not exists(select 1 from private.platform_content_holds h where h.kind='shop' and h.target=s.id)) end
$$;
create function private.walkin_create(shop uuid,branch uuid,service uuid,barber uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare actor uuid:=auth.uid(); customer uuid; person text; v public.services%rowtype; result uuid; t timestamptz:=now();
begin
 if not private.walkin_verified(actor,'customer') then raise exception 'verified_customer_required';end if;
 select p.display_name into person from public.profiles p where p.id=actor for update;
 if exists(select 1 from public.appointments a where a.booked_user_id=actor and a.status in ('confirmed','pending')) then raise exception 'active_booking';end if;
 if not exists(select 1 from public.branches b join public.shops s on s.id=b.shop_id where b.id=branch and b.shop_id=shop and b.is_active and s.public_page_enabled and s.public_listing and not exists(select 1 from private.platform_content_holds h where h.kind='shop' and h.target=s.id)) then raise exception 'visit_unavailable';end if;
 if not private.walkin_verified(barber,'barber') or not exists(select 1 from public.branch_barbers bb where bb.branch_id=branch and bb.barber_user_id=barber and bb.is_active) then raise exception 'visit_unavailable';end if;
 select * into v from public.services x where x.id=service and x.branch_id=branch and x.is_active and x.price>0 and x.price<=1000000 and x.duration_minutes between 1 and 480 for share;
 if not found then raise exception 'visit_unavailable';end if;
 select c.id into customer from public.customers c where c.branch_id=branch and c.user_id=actor order by c.created_at,c.id limit 1;
 if customer is null then insert into public.customers(branch_id,user_id,display_name) values(branch,actor,person) returning id into customer;end if;
 insert into public.appointments(branch_id,customer_id,barber_user_id,service_id,starts_at,ends_at,status,customer_booked)
 values(branch,customer,barber,service,t,t+make_interval(mins=>v.duration_minutes),'confirmed',true) returning id into result;
 insert into private.walkin_visits(appointment_id,barber_user_id) values(result,barber);
 return result;
exception when exclusion_violation then raise exception 'barber_busy';
end $$;
CREATE OR REPLACE FUNCTION private.checkout_quote_internal_v2(booking uuid, extras uuid[], redeem_service boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE a public.appointments; salon uuid; salon_name text; gross numeric; base numeric; regular_base numeric; promotion_saving numeric:=0; curr text; gift private.reward_credits; discount numeric:=0; actual_id uuid; applied_value numeric:=0; complimentary jsonb; offer jsonb; first_blocked jsonb; chosen jsonb; choice_service public.services; min_required numeric; gift_available boolean; selected_count integer; extra_total numeric; extra_rows jsonb; options jsonb;
BEGIN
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
END $function$
;
CREATE OR REPLACE FUNCTION private.checkout_commit_internal_v2(booking uuid, extras uuid[], redeem_service boolean, expected_due numeric, expected_discount numeric, expected_gift uuid, expected_gift_value numeric, completed_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE a public.appointments; q jsonb; salon uuid; curr text; gross numeric; discount numeric; paid numeric; credit uuid; consumed numeric; policy private.reward_programs; visits int; reward numeric:=0; gift_expiry timestamptz; eligible boolean; gift_type text:='cash'; gift_name text; gift_service public.services; extra_rows jsonb; complimentary jsonb;
BEGIN
 SELECT * INTO a FROM public.appointments WHERE id=booking FOR UPDATE;
 IF NOT FOUND OR a.status NOT IN ('pending','confirmed') THEN RAISE EXCEPTION 'booking_unavailable'; END IF;
 IF a.booked_user_id IS NOT NULL THEN PERFORM 1 FROM public.profiles WHERE id=a.booked_user_id FOR UPDATE; END IF;
 q:=private.checkout_quote_internal_v2(booking,extras,redeem_service); salon:=(q->>'shop_id')::uuid; curr:=q->>'currency'; gross:=(q->>'gross')::numeric; discount:=(q->>'discount')::numeric; paid:=(q->>'due')::numeric; credit:=(q->>'gift_id')::uuid;
 IF expected_due IS DISTINCT FROM paid OR expected_discount IS DISTINCT FROM discount OR expected_gift IS DISTINCT FROM credit OR expected_gift_value IS DISTINCT FROM (q->>'gift_value')::numeric THEN RAISE EXCEPTION 'checkout_quote_changed'; END IF;
 IF coalesce(redeem_service,false) AND (q->>'complimentary_service') IS NULL THEN RAISE EXCEPTION 'gift_not_eligible'; END IF;
 extra_rows:=q->'extras'; complimentary:=NULLIF(q->'complimentary_service','null'::jsonb);
 eligible:=a.customer_booked AND a.booked_user_id IS NOT NULL AND paid>0;
 IF eligible THEN SELECT * INTO policy FROM private.reward_programs WHERE shop_id=salon AND currency=curr FOR SHARE; eligible:=FOUND AND policy.enabled; END IF;
 INSERT INTO private.checkout_receipts(appointment_id,shop_id,customer_user_id,currency,gross,discount,paid,qualifies,completed_by,paid_extras,complimentary_service)
 VALUES(booking,salon,a.booked_user_id,curr,gross,discount,paid,eligible,completed_actor,extra_rows,complimentary);
 IF credit IS NOT NULL THEN
  SELECT remaining INTO consumed FROM private.reward_credits WHERE id=credit AND remaining>0 AND expires_at>now() AND customer_user_id=a.booked_user_id AND shop_id=salon AND currency=curr FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'checkout_quote_changed'; END IF;
  UPDATE private.reward_credits SET remaining=0 WHERE id=credit;
  INSERT INTO private.reward_redemptions(appointment_id,credit_id,amount) VALUES(booking,credit,consumed);
 END IF;
 UPDATE public.appointments SET status='completed' WHERE id=booking;
 UPDATE public.customers SET visits_count=visits_count+1,last_visit_at=now() WHERE id=a.customer_id;
 IF eligible THEN
  SELECT count(*) INTO visits FROM private.checkout_receipts r WHERE r.customer_user_id=a.booked_user_id AND r.shop_id=salon AND r.currency=curr AND r.qualifies;
  IF visits%policy.every_visits=0 THEN
   IF policy.reward_kind='service' THEN
    SELECT s.* INTO gift_service FROM public.services s JOIN public.branches b ON b.id=s.branch_id WHERE s.id=policy.gift_service_id AND b.shop_id=salon AND b.is_active AND s.is_active AND s.currency::text=curr AND s.price>0 AND s.price<=1000000;
    IF FOUND THEN reward:=gift_service.price;gift_type:='service';gift_name:=gift_service.name; END IF;
   ELSE reward:=round(CASE WHEN policy.reward_kind='fixed' THEN policy.value ELSE paid*policy.value/100 END,2);
   END IF;
   IF reward>0 THEN gift_expiry:=now()+make_interval(days=>policy.valid_days);
    INSERT INTO private.reward_credits(source_appointment_id,shop_id,customer_user_id,currency,amount,remaining,expires_at,gift_kind,min_invoice,gift_service_name)
    VALUES(booking,salon,a.booked_user_id,curr,reward,reward,gift_expiry,gift_type,policy.min_invoice,gift_name);
   END IF;
  END IF;
 END IF;
 RETURN q||jsonb_build_object('reward',reward,'reward_kind',gift_type,'reward_service',gift_name,'reward_min_invoice',policy.min_invoice,'expires_at',gift_expiry);
END $function$
;

revoke all on function private.checkout_quote_internal_v2(uuid,uuid[],boolean),private.checkout_commit_internal_v2(uuid,uuid[],boolean,numeric,numeric,uuid,numeric,uuid) from public,anon,authenticated,service_role;
-- Keep the existing API, including old API callers, but require customer approval for all QR visits.
create or replace function private.checkout_quote_v2(booking uuid,extras uuid[],redeem_service boolean) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if not private.can_checkout(booking) then raise exception 'forbidden';end if;
 return private.checkout_quote_internal_v2(booking,extras,redeem_service)||jsonb_build_object('walkin',exists(select 1 from private.walkin_visits w where w.appointment_id=booking));
end $$;
create function private.walkin_invoice_signature(q jsonb) returns jsonb language sql immutable set search_path='' as $$ select q-'extra_options'-'gift_offer' $$;
revoke all on function private.walkin_invoice_signature(jsonb) from public,anon,authenticated;
create or replace function private.checkout_complete_v2(booking uuid, extras uuid[], redeem_service boolean, expected_due numeric, expected_discount numeric, expected_gift uuid, expected_gift_value numeric) returns jsonb language plpgsql security definer set search_path='' as $$
declare w private.walkin_visits%rowtype; a public.appointments%rowtype; q jsonb;
begin
 if not private.can_checkout(booking) then raise exception 'forbidden';end if;
 select * into a from public.appointments x where x.id=booking for update;
 if not found or a.status not in ('confirmed','pending') then raise exception 'booking_unavailable';end if;
 select * into w from private.walkin_visits x where x.appointment_id=booking for update;
 if not found then return private.checkout_commit_internal_v2(booking,extras,redeem_service,expected_due,expected_discount,expected_gift,expected_gift_value,auth.uid());end if;
 if w.state='done' or a.barber_user_id is distinct from w.barber_user_id or w.barber_user_id is distinct from auth.uid() or not private.walkin_verified(auth.uid(),'barber') or not private.walkin_verified(a.booked_user_id,'customer') or not exists(select 1 from public.branch_barbers bb join public.branches b on b.id=bb.branch_id where bb.branch_id=a.branch_id and bb.barber_user_id=auth.uid() and bb.is_active and b.is_active) then raise exception 'forbidden';end if;
 perform 1 from public.profiles where id=a.booked_user_id for update;
 q:=private.checkout_quote_internal_v2(booking,extras,redeem_service);
 if expected_due is distinct from (q->>'due')::numeric or expected_discount is distinct from (q->>'discount')::numeric or expected_gift is distinct from (q->>'gift_id')::uuid or expected_gift_value is distinct from (q->>'gift_value')::numeric then raise exception 'checkout_quote_changed';end if;
 if coalesce(redeem_service,false) and (q->>'complimentary_service') is null then raise exception 'gift_not_eligible';end if;
 update private.walkin_visits x set state='awaiting',invoice_token=gen_random_uuid(),invoice=private.walkin_invoice_signature(q),extra_services=coalesce(extras,array[]::uuid[]),redeem_service=coalesce(checkout_complete_v2.redeem_service,false),submitted_at=now() where x.appointment_id=booking;
 return jsonb_build_object('awaiting_customer',true,'reward',0);
end $$;
create function private.walkin_list() returns jsonb language sql stable security definer set search_path='' as $$
 select coalesce(jsonb_agg(to_jsonb(q) order by q.created_at desc),'[]'::jsonb) from (
 select w.appointment_id id,w.created_at,s.name shop,b.name branch,v.name service,p.display_name barber,
 case when a.status not in ('confirmed','pending','completed') then a.status::text when w.state='awaiting' and w.submitted_at<=now()-interval '24 hours' then 'expired' else w.state end state,
 case when w.state='awaiting' and a.status in ('confirmed','pending') and w.submitted_at>now()-interval '24 hours' then w.invoice_token end token,
 case when w.state='awaiting' and a.status in ('confirmed','pending') and w.submitted_at>now()-interval '24 hours' then w.invoice end invoice
 from private.walkin_visits w join public.appointments a on a.id=w.appointment_id join public.branches b on b.id=a.branch_id join public.shops s on s.id=b.shop_id left join public.services v on v.id=a.service_id left join public.profiles p on p.id=w.barber_user_id
 where private.walkin_verified(auth.uid(),'customer') and a.booked_user_id=auth.uid() and w.created_at>now()-interval '30 days'
 order by w.created_at desc limit 20) q
$$;
create function private.walkin_confirm(booking uuid,token uuid,accepted boolean) returns jsonb language plpgsql security definer set search_path='' as $$
declare w private.walkin_visits%rowtype; a public.appointments%rowtype; q jsonb; result jsonb;
begin
 if not private.walkin_verified(auth.uid(),'customer') then raise exception 'verified_customer_required';end if;
 select * into a from public.appointments x where x.id=booking and x.booked_user_id=auth.uid() for update;
 if not found then raise exception 'not_authorized';end if;
 select * into w from private.walkin_visits x where x.appointment_id=booking for update;
 if not found or token is null or w.invoice_token is distinct from token or accepted is null then raise exception 'invoice_changed';end if;
 if w.state='done' and a.status='completed' then return jsonb_build_object('already_done',true);end if;
 if a.status not in ('confirmed','pending') or w.state<>'awaiting' or w.submitted_at<=now()-interval '24 hours' then raise exception 'invoice_changed';end if;
 if not accepted then update private.walkin_visits set state='declined' where appointment_id=booking;return jsonb_build_object('declined',true);end if;
 if a.barber_user_id is distinct from w.barber_user_id or not private.walkin_verified(w.barber_user_id,'barber') or not exists(select 1 from public.branch_barbers bb join public.branches b on b.id=bb.branch_id where bb.branch_id=a.branch_id and bb.barber_user_id=w.barber_user_id and bb.is_active and b.is_active) then raise exception 'invoice_changed';end if;
 perform 1 from public.profiles where id=a.booked_user_id for update;
 q:=private.checkout_quote_internal_v2(booking,w.extra_services,w.redeem_service);
 if private.walkin_invoice_signature(q) is distinct from w.invoice then raise exception 'checkout_quote_changed';end if;
 result:=private.checkout_commit_internal_v2(booking,w.extra_services,w.redeem_service,(q->>'due')::numeric,(q->>'discount')::numeric,(q->>'gift_id')::uuid,(q->>'gift_value')::numeric,w.barber_user_id);
 update private.walkin_visits set state='done',confirmed_at=now() where appointment_id=booking;
 return result;
end $$;
create function public.walkin_options(shop uuid) returns jsonb language sql stable security invoker set search_path='' as $$select private.walkin_options(shop)$$;
create function public.walkin_create(shop uuid,branch uuid,service uuid,barber uuid) returns uuid language sql security invoker set search_path='' as $$select private.walkin_create(shop,branch,service,barber)$$;
create function public.walkin_list() returns jsonb language sql stable security invoker set search_path='' as $$select private.walkin_list()$$;
create function public.walkin_confirm(booking uuid,token uuid,accepted boolean) returns jsonb language sql security invoker set search_path='' as $$select private.walkin_confirm(booking,token,accepted)$$;
revoke all on function private.walkin_options(uuid),public.walkin_options(uuid),private.walkin_create(uuid,uuid,uuid,uuid),public.walkin_create(uuid,uuid,uuid,uuid),private.walkin_list(),public.walkin_list(),private.walkin_confirm(uuid,uuid,boolean),public.walkin_confirm(uuid,uuid,boolean) from public,anon,authenticated;
grant execute on function private.walkin_options(uuid),public.walkin_options(uuid),private.walkin_create(uuid,uuid,uuid,uuid),public.walkin_create(uuid,uuid,uuid,uuid),private.walkin_list(),public.walkin_list(),private.walkin_confirm(uuid,uuid,boolean),public.walkin_confirm(uuid,uuid,boolean) to authenticated;
