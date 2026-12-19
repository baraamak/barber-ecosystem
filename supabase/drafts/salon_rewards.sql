-- Cash-equivalent salon discount credits (not cash or transferable funds).
ALTER TABLE public.appointments ADD COLUMN customer_booked boolean NOT NULL DEFAULT false,
 ADD COLUMN price_at_booking numeric(14,2), ADD COLUMN booking_currency text;
CREATE TABLE private.reward_programs (
 shop_id uuid NOT NULL REFERENCES public.shops(id) ON DELETE CASCADE,
 currency text NOT NULL CHECK(currency ~ '^[A-Z]{3}$'), enabled boolean NOT NULL DEFAULT false,
 reward_kind text NOT NULL CHECK(reward_kind IN ('fixed','percent')), value numeric(12,2) NOT NULL CHECK(value>0 AND value<=1000000),
 every_visits int NOT NULL CHECK(every_visits BETWEEN 1 AND 100), valid_days int NOT NULL CHECK(valid_days BETWEEN 1 AND 365),
 updated_at timestamptz NOT NULL DEFAULT now(), PRIMARY KEY(shop_id,currency), CHECK(reward_kind!='percent' OR value<=100)
);
CREATE TABLE private.checkout_receipts (
 appointment_id uuid PRIMARY KEY REFERENCES public.appointments(id) ON DELETE RESTRICT, shop_id uuid NOT NULL REFERENCES public.shops(id) ON DELETE RESTRICT,
 customer_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL, currency text NOT NULL, gross numeric(14,2) NOT NULL CHECK(gross>=0),
 discount numeric(14,2) NOT NULL CHECK(discount>=0 AND discount<=gross), paid numeric(14,2) NOT NULL CHECK(paid=gross-discount),
 qualifies boolean NOT NULL, completed_at timestamptz NOT NULL DEFAULT now(), completed_by uuid REFERENCES auth.users(id) ON DELETE SET NULL
);
CREATE TABLE private.reward_credits (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),source_appointment_id uuid UNIQUE NOT NULL REFERENCES private.checkout_receipts(appointment_id) ON DELETE RESTRICT,
 shop_id uuid NOT NULL REFERENCES public.shops(id) ON DELETE RESTRICT,customer_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
 currency text NOT NULL,amount numeric(14,2) NOT NULL CHECK(amount>0),remaining numeric(14,2) NOT NULL CHECK(remaining>=0 AND remaining<=amount),
 awarded_at timestamptz NOT NULL DEFAULT now(),expires_at timestamptz NOT NULL CHECK(expires_at>awarded_at),seen_at timestamptz
);
CREATE TABLE private.reward_redemptions (appointment_id uuid PRIMARY KEY REFERENCES private.checkout_receipts(appointment_id) ON DELETE RESTRICT,
 credit_id uuid NOT NULL REFERENCES private.reward_credits(id) ON DELETE RESTRICT, amount numeric(14,2) NOT NULL CHECK(amount>0));
CREATE INDEX reward_credits_wallet_idx ON private.reward_credits(customer_user_id,shop_id,currency,expires_at) WHERE remaining>0;
CREATE INDEX receipts_visits_idx ON private.checkout_receipts(customer_user_id,shop_id,currency) WHERE qualifies;
ALTER TABLE private.reward_programs ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.checkout_receipts ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.reward_credits ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.reward_redemptions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.reward_programs,private.checkout_receipts,private.reward_credits,private.reward_redemptions FROM PUBLIC,anon,authenticated;
CREATE FUNCTION private.capture_checkout_fields() RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path='' AS $$
BEGIN
 IF TG_OP='INSERT' THEN
  IF current_user IN ('authenticated','anon') THEN NEW.customer_booked:=false; END IF;
  IF NEW.status='completed' THEN RAISE EXCEPTION 'checkout_required'; END IF;
  SELECT s.price,trim(s.currency) INTO NEW.price_at_booking,NEW.booking_currency FROM public.services s WHERE s.id=NEW.service_id AND s.branch_id=NEW.branch_id;
 ELSE
  IF NEW.customer_booked IS DISTINCT FROM OLD.customer_booked OR NEW.price_at_booking IS DISTINCT FROM OLD.price_at_booking OR NEW.booking_currency IS DISTINCT FROM OLD.booking_currency THEN RAISE EXCEPTION 'immutable_booking_price'; END IF;
  IF OLD.customer_booked AND (NEW.customer_id IS DISTINCT FROM OLD.customer_id OR NEW.branch_id IS DISTINCT FROM OLD.branch_id OR NEW.service_id IS DISTINCT FROM OLD.service_id) THEN RAISE EXCEPTION 'immutable_app_booking'; END IF;
  IF OLD.status='completed' AND NEW.status IS DISTINCT FROM OLD.status THEN RAISE EXCEPTION 'checkout_already_completed'; END IF;
  IF NEW.status='completed' AND OLD.status<>'completed' AND current_user IN ('authenticated','anon') THEN RAISE EXCEPTION 'checkout_required'; END IF;
  IF NOT OLD.customer_booked AND NEW.service_id IS DISTINCT FROM OLD.service_id AND OLD.status<>'completed' THEN
   SELECT s.price,trim(s.currency) INTO NEW.price_at_booking,NEW.booking_currency FROM public.services s WHERE s.id=NEW.service_id AND s.branch_id=NEW.branch_id;
  END IF;
 END IF; RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION private.capture_checkout_fields() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER capture_checkout_fields BEFORE INSERT OR UPDATE ON public.appointments FOR EACH ROW EXECUTE FUNCTION private.capture_checkout_fields();
CREATE OR REPLACE FUNCTION private.mobile_book(slot uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare actor uuid:=auth.uid(); customer uuid; person text; chosen record;
begin
 -- Serialize customer bookings across branches and devices.
 select display_name into person from public.profiles where id=actor and account_type='customer' for update;
 if not found then raise exception 'customer_required'; end if;
 if exists(select 1 from public.appointments a join public.customers c on c.id=a.customer_id
 where c.user_id=actor and a.status in ('pending','confirmed')) then raise exception 'active_booking'; end if;
 select t.*,s.branch_id,s.duration_minutes into chosen from public.offered_times t join public.services s on s.id=t.service_id
 where t.id=slot for update of t;
 if not found or not exists(select 1 from public.mobile_open_times() o where o.id=slot) then raise exception 'slot_taken'; end if;
 select id into customer from public.customers where branch_id=chosen.branch_id and user_id=actor order by created_at limit 1;
 if customer is null then
 insert into public.customers(branch_id,user_id,display_name) values(chosen.branch_id,actor,person) returning id into customer;
 end if;
 insert into public.appointments(branch_id,customer_id,barber_user_id,service_id,starts_at,ends_at,status,customer_booked)
 values(chosen.branch_id,customer,chosen.barber_id,chosen.service_id,chosen.starts_at,chosen.starts_at+make_interval(mins=>chosen.duration_minutes),'confirmed',true);
 delete from public.offered_times where id=slot;
end $function$
;
CREATE OR REPLACE FUNCTION private.mobile_agenda()
 RETURNS TABLE(id uuid, starts_at timestamp with time zone, service text, counterpart text, branch text, status text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select a.id,a.starts_at,s.name,case when a.barber_user_id=auth.uid() then c.display_name else p.display_name end,b.name,a.status::text
 from public.appointments a join public.customers c on c.id=a.customer_id left join public.services s on s.id=a.service_id
 left join public.profiles p on p.id=a.barber_user_id join public.branches b on b.id=a.branch_id
 where (c.user_id=auth.uid() and a.status in ('confirmed','pending')) or
 (a.barber_user_id=auth.uid() and a.starts_at <= now()+interval '72 hours' and a.status in ('confirmed','pending'))
 order by a.starts_at
$function$
;
CREATE FUNCTION private.can_reward_manage(shop uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT auth.uid() IS NOT NULL AND (EXISTS(SELECT 1 FROM public.shops s JOIN public.organization_members m ON m.organization_id=s.organization_id WHERE s.id=shop AND m.user_id=auth.uid() AND m.role IN ('owner','co_owner','organization_admin')) OR EXISTS(SELECT 1 FROM public.shop_members m WHERE m.shop_id=shop AND m.user_id=auth.uid() AND m.role='shop_manager'));
$$;
CREATE FUNCTION private.can_checkout(booking uuid) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT auth.uid() IS NOT NULL AND EXISTS(SELECT 1 FROM public.appointments a JOIN public.branches b ON b.id=a.branch_id WHERE a.id=booking AND (private.can_reward_manage(b.shop_id) OR (a.barber_user_id=auth.uid() AND EXISTS(SELECT 1 FROM public.branch_barbers bb WHERE bb.branch_id=a.branch_id AND bb.barber_user_id=auth.uid() AND bb.is_active)) OR EXISTS(SELECT 1 FROM public.shop_members m WHERE m.shop_id=b.shop_id AND m.user_id=auth.uid() AND m.role IN ('branch_manager','receptionist'))));
$$;
CREATE FUNCTION private.reward_settings(shop uuid) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN IF NOT private.can_reward_manage(shop) THEN RAISE EXCEPTION 'forbidden'; END IF;
 RETURN COALESCE((SELECT jsonb_agg(to_jsonb(p)-'shop_id' ORDER BY p.currency) FROM private.reward_programs p WHERE p.shop_id=shop),'[]'::jsonb); END $$;
CREATE FUNCTION private.reward_save(shop uuid,curr text,active boolean,kind text,reward numeric,visits int,days int) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN IF NOT private.can_reward_manage(shop) THEN RAISE EXCEPTION 'forbidden'; END IF;
 IF active IS NULL OR curr IS NULL OR curr !~ '^[A-Z]{3}$' OR kind IS NULL OR kind NOT IN ('fixed','percent') OR reward IS NULL OR reward::text IN ('NaN','Infinity','-Infinity') OR reward<=0 OR reward>1000000 OR (kind='percent' AND reward>100) OR visits IS NULL OR visits NOT BETWEEN 1 AND 100 OR days IS NULL OR days NOT BETWEEN 1 AND 365 THEN RAISE EXCEPTION 'invalid_reward_settings'; END IF;
 INSERT INTO private.reward_programs(shop_id,currency,enabled,reward_kind,value,every_visits,valid_days) VALUES(shop,curr,active,kind,reward,visits,days)
 ON CONFLICT(shop_id,currency) DO UPDATE SET enabled=EXCLUDED.enabled,reward_kind=EXCLUDED.reward_kind,value=EXCLUDED.value,every_visits=EXCLUDED.every_visits,valid_days=EXCLUDED.valid_days,updated_at=now(); END $$;
CREATE FUNCTION private.checkout_quote(booking uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE a public.appointments; salon uuid; salon_name text; gross numeric; curr text; gift private.reward_credits; discount numeric:=0;
BEGIN IF NOT private.can_checkout(booking) THEN RAISE EXCEPTION 'forbidden'; END IF;
 SELECT * INTO a FROM public.appointments WHERE id=booking;
 IF a.status NOT IN ('confirmed','pending') THEN RAISE EXCEPTION 'booking_unavailable'; END IF;
 IF a.starts_at>now() THEN RAISE EXCEPTION 'checkout_too_early'; END IF;
 SELECT b.shop_id,s.name INTO salon,salon_name FROM public.branches b JOIN public.shops s ON s.id=b.shop_id WHERE b.id=a.branch_id;
 gross:=a.price_at_booking; curr:=a.booking_currency;
 IF gross IS NULL THEN SELECT price,trim(currency) INTO gross,curr FROM public.services WHERE id=a.service_id AND branch_id=a.branch_id; END IF;
 IF gross IS NULL OR curr IS NULL OR gross<0 THEN RAISE EXCEPTION 'missing_booking_price'; END IF;
 IF a.customer_booked AND a.booked_user_id IS NOT NULL THEN
  SELECT * INTO gift FROM private.reward_credits c WHERE c.shop_id=salon AND c.customer_user_id=a.booked_user_id AND c.currency=curr AND c.remaining>0 AND c.expires_at>now() ORDER BY c.expires_at,c.id LIMIT 1;
  IF FOUND THEN discount:=least(gross,gift.remaining); END IF; END IF;
 RETURN jsonb_build_object('gross',gross,'discount',discount,'due',gross-discount,'currency',curr,'shop',salon_name,'shop_id',salon,'gift_id',gift.id,'customer_booked',a.customer_booked); END $$;
CREATE FUNCTION private.checkout_complete(booking uuid,expected_due numeric,expected_discount numeric) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE a public.appointments; q jsonb; salon uuid; curr text; gross numeric; discount numeric; paid numeric; credit uuid; policy private.reward_programs; visits int; reward numeric:=0; gift_expiry timestamptz; eligible boolean;
BEGIN IF NOT private.can_checkout(booking) THEN RAISE EXCEPTION 'forbidden'; END IF;
 SELECT * INTO a FROM public.appointments WHERE id=booking FOR UPDATE;
 IF NOT FOUND OR a.status NOT IN ('pending','confirmed') THEN RAISE EXCEPTION 'booking_unavailable'; END IF;
 IF a.booked_user_id IS NOT NULL THEN PERFORM 1 FROM public.profiles WHERE id=a.booked_user_id FOR UPDATE; END IF;
 q:=private.checkout_quote(booking); salon:=(q->>'shop_id')::uuid; curr:=q->>'currency'; gross:=(q->>'gross')::numeric; discount:=(q->>'discount')::numeric; paid:=(q->>'due')::numeric; credit:=(q->>'gift_id')::uuid;
 IF expected_due IS DISTINCT FROM paid OR expected_discount IS DISTINCT FROM discount THEN RAISE EXCEPTION 'checkout_quote_changed'; END IF;
 eligible:=a.customer_booked AND a.booked_user_id IS NOT NULL AND paid>0;
 IF eligible THEN SELECT * INTO policy FROM private.reward_programs WHERE shop_id=salon AND currency=curr FOR SHARE; eligible:=FOUND AND policy.enabled; END IF;
 INSERT INTO private.checkout_receipts(appointment_id,shop_id,customer_user_id,currency,gross,discount,paid,qualifies,completed_by) VALUES(booking,salon,a.booked_user_id,curr,gross,discount,paid,eligible,auth.uid());
 IF discount>0 THEN
  UPDATE private.reward_credits SET remaining=remaining-discount WHERE id=credit AND remaining>=discount AND expires_at>now() AND customer_user_id=a.booked_user_id AND shop_id=salon AND currency=curr;
  IF NOT FOUND THEN RAISE EXCEPTION 'checkout_quote_changed'; END IF;
  INSERT INTO private.reward_redemptions(appointment_id,credit_id,amount) VALUES(booking,credit,discount); END IF;
 UPDATE public.appointments SET status='completed' WHERE id=booking;
 UPDATE public.customers SET visits_count=visits_count+1,last_visit_at=now() WHERE id=a.customer_id;
 IF eligible THEN
  SELECT count(*) INTO visits FROM private.checkout_receipts r WHERE r.customer_user_id=a.booked_user_id AND r.shop_id=salon AND r.currency=curr AND r.qualifies;
  IF visits%policy.every_visits=0 THEN
   reward:=round(CASE WHEN policy.reward_kind='fixed' THEN policy.value ELSE paid*policy.value/100 END,2);
   IF reward>0 THEN gift_expiry:=now()+make_interval(days=>policy.valid_days);
    INSERT INTO private.reward_credits(source_appointment_id,shop_id,customer_user_id,currency,amount,remaining,expires_at) VALUES(booking,salon,a.booked_user_id,curr,reward,reward,gift_expiry); END IF;
  END IF;
 END IF;
 RETURN q||jsonb_build_object('reward',reward,'expires_at',gift_expiry); END $$;
CREATE FUNCTION private.reward_wallet() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT COALESCE(jsonb_agg(jsonb_build_object('id',c.id,'shop_id',c.shop_id,'shop',s.name,'currency',c.currency,'amount',c.amount,'remaining',c.remaining,'awarded_at',c.awarded_at,'expires_at',c.expires_at,'seen',c.seen_at IS NOT NULL,'status',CASE WHEN c.remaining=0 THEN 'used' WHEN c.expires_at<=now() THEN 'expired' ELSE 'available' END) ORDER BY c.awarded_at DESC),'[]'::jsonb)
 FROM private.reward_credits c JOIN public.shops s ON s.id=c.shop_id WHERE auth.uid() IS NOT NULL AND c.customer_user_id=auth.uid();
$$;
CREATE FUNCTION private.reward_seen(credit uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
BEGIN IF auth.uid() IS NULL THEN RAISE EXCEPTION 'forbidden'; END IF;
 UPDATE private.reward_credits SET seen_at=coalesce(seen_at,now()) WHERE id=credit AND customer_user_id=auth.uid(); IF NOT FOUND THEN RAISE EXCEPTION 'forbidden'; END IF; END $$;

CREATE FUNCTION public.reward_settings(shop uuid) RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$ SELECT private.reward_settings(shop); $$;
REVOKE ALL ON FUNCTION private.reward_settings(uuid),public.reward_settings(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.reward_settings(uuid),public.reward_settings(uuid) TO authenticated;

CREATE FUNCTION public.reward_save(shop uuid,curr text,active boolean,kind text,reward numeric,visits int,days int) RETURNS void LANGUAGE sql  SECURITY INVOKER SET search_path='' AS $$ SELECT private.reward_save(shop,curr,active,kind,reward,visits,days); $$;
REVOKE ALL ON FUNCTION private.reward_save(uuid,text,boolean,text,numeric,int,int),public.reward_save(uuid,text,boolean,text,numeric,int,int) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.reward_save(uuid,text,boolean,text,numeric,int,int),public.reward_save(uuid,text,boolean,text,numeric,int,int) TO authenticated;

CREATE FUNCTION public.checkout_quote(booking uuid) RETURNS jsonb LANGUAGE sql  SECURITY INVOKER SET search_path='' AS $$ SELECT private.checkout_quote(booking); $$;
REVOKE ALL ON FUNCTION private.checkout_quote(uuid),public.checkout_quote(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.checkout_quote(uuid),public.checkout_quote(uuid) TO authenticated;

CREATE FUNCTION public.checkout_complete(booking uuid,expected_due numeric,expected_discount numeric) RETURNS jsonb LANGUAGE sql  SECURITY INVOKER SET search_path='' AS $$ SELECT private.checkout_complete(booking,expected_due,expected_discount); $$;
REVOKE ALL ON FUNCTION private.checkout_complete(uuid,numeric,numeric),public.checkout_complete(uuid,numeric,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.checkout_complete(uuid,numeric,numeric),public.checkout_complete(uuid,numeric,numeric) TO authenticated;

CREATE FUNCTION public.reward_wallet() RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$ SELECT private.reward_wallet(); $$;
REVOKE ALL ON FUNCTION private.reward_wallet(),public.reward_wallet() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.reward_wallet(),public.reward_wallet() TO authenticated;

CREATE FUNCTION public.reward_seen(credit uuid) RETURNS void LANGUAGE sql  SECURITY INVOKER SET search_path='' AS $$ SELECT private.reward_seen(credit); $$;
REVOKE ALL ON FUNCTION private.reward_seen(uuid),public.reward_seen(uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.reward_seen(uuid),public.reward_seen(uuid) TO authenticated;
REVOKE ALL ON FUNCTION private.can_reward_manage(uuid),private.can_checkout(uuid) FROM PUBLIC,anon,authenticated;
