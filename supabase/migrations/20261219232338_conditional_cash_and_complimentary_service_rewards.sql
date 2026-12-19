-- Reward redemption requires a paid invoice strictly above both the configured threshold and gift value.
ALTER TABLE private.reward_programs DROP CONSTRAINT reward_programs_reward_kind_check,
 ADD CONSTRAINT reward_programs_reward_kind_check CHECK(reward_kind IN ('fixed','percent','service')),
 ADD COLUMN min_invoice numeric(14,2) NOT NULL DEFAULT 800 CHECK(min_invoice>=0 AND min_invoice<=1000000000),
 ADD COLUMN gift_service_id uuid,
 ADD CONSTRAINT reward_programs_service_check CHECK((reward_kind='service')=(gift_service_id IS NOT NULL));
ALTER TABLE private.reward_credits
 ADD COLUMN gift_kind text NOT NULL DEFAULT 'cash' CHECK(gift_kind IN ('cash','service')),
 ADD COLUMN min_invoice numeric(14,2) NOT NULL DEFAULT 800 CHECK(min_invoice>=0 AND min_invoice<=1000000000),
 ADD COLUMN gift_service_name text,
 ADD CONSTRAINT reward_credits_service_check CHECK((gift_kind='service')=(gift_service_name IS NOT NULL));
ALTER TABLE private.checkout_receipts ADD COLUMN paid_extras jsonb NOT NULL DEFAULT '[]'::jsonb CHECK(jsonb_typeof(paid_extras)='array'),
 ADD COLUMN complimentary_service jsonb CHECK(complimentary_service IS NULL OR jsonb_typeof(complimentary_service)='object');

CREATE FUNCTION private.reward_options(shop uuid,curr text) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path='' AS $$
BEGIN
 IF NOT private.can_reward_manage(shop) THEN RAISE EXCEPTION 'forbidden'; END IF;
 RETURN COALESCE((SELECT jsonb_agg(jsonb_build_object('id',s.id,'name',s.name,'branch',b.name,'price',s.price) ORDER BY b.name,s.name)
 FROM public.services s JOIN public.branches b ON b.id=s.branch_id WHERE b.shop_id=shop AND b.is_active AND s.is_active AND s.currency::text=curr AND s.price>0 AND s.price<=1000000),'[]'::jsonb);
END $$;
CREATE FUNCTION private.reward_save_v2(shop uuid,curr text,active boolean,kind text,reward numeric,visits int,days int,min_total numeric,gift_service uuid) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE v numeric;
BEGIN
 IF NOT private.can_reward_manage(shop) THEN RAISE EXCEPTION 'forbidden'; END IF;
 IF active IS NULL OR curr IS NULL OR curr !~ '^[A-Z]{3}$' OR kind IS NULL OR kind NOT IN ('fixed','percent','service') OR min_total IS NULL OR min_total::text IN ('NaN','Infinity','-Infinity') OR min_total<0 OR min_total>1000000000 OR visits IS NULL OR visits NOT BETWEEN 1 AND 100 OR days IS NULL OR days NOT BETWEEN 1 AND 365 THEN RAISE EXCEPTION 'invalid_reward_settings'; END IF;
 IF kind='service' THEN
  SELECT s.price INTO v FROM public.services s JOIN public.branches b ON b.id=s.branch_id WHERE s.id=gift_service AND b.shop_id=shop AND b.is_active AND s.is_active AND s.currency::text=curr AND s.price>0 AND s.price<=1000000;
  IF NOT FOUND THEN RAISE EXCEPTION 'invalid_gift_service'; END IF;
 ELSE
  IF gift_service IS NOT NULL OR reward IS NULL OR reward::text IN ('NaN','Infinity','-Infinity') OR reward<=0 OR reward>1000000 OR (kind='percent' AND reward>100) THEN RAISE EXCEPTION 'invalid_reward_settings'; END IF;
  v:=reward;
 END IF;
 INSERT INTO private.reward_programs(shop_id,currency,enabled,reward_kind,value,every_visits,valid_days,min_invoice,gift_service_id) VALUES(shop,curr,active,kind,v,visits,days,min_total,gift_service)
 ON CONFLICT(shop_id,currency) DO UPDATE SET enabled=EXCLUDED.enabled,reward_kind=EXCLUDED.reward_kind,value=EXCLUDED.value,every_visits=EXCLUDED.every_visits,valid_days=EXCLUDED.valid_days,min_invoice=EXCLUDED.min_invoice,gift_service_id=EXCLUDED.gift_service_id,updated_at=now();
END $$;
-- Legacy cached clients retain the threshold and cannot create a service gift without selecting its service.
CREATE OR REPLACE FUNCTION private.reward_save(shop uuid,curr text,active boolean,kind text,reward numeric,visits int,days int) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE minimum numeric;
BEGIN
 IF NOT private.can_reward_manage(shop) THEN RAISE EXCEPTION 'forbidden'; END IF;
 SELECT min_invoice INTO minimum FROM private.reward_programs WHERE shop_id=shop AND currency=curr;
 PERFORM private.reward_save_v2(shop,curr,active,kind,reward,visits,days,coalesce(minimum,800),NULL);
END $$;

CREATE FUNCTION private.checkout_quote_v2(booking uuid,extras uuid[],redeem_service boolean) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE a public.appointments; salon uuid; salon_name text; gross numeric; base numeric; curr text; gift private.reward_credits; discount numeric:=0; actual_id uuid; applied_value numeric:=0; complimentary jsonb; offer jsonb; first_blocked jsonb; chosen jsonb; choice_service public.services; min_required numeric; gift_available boolean; selected_count integer; extra_total numeric; extra_rows jsonb; options jsonb;
BEGIN
 IF NOT private.can_checkout(booking) THEN RAISE EXCEPTION 'forbidden'; END IF;
 SELECT * INTO a FROM public.appointments WHERE id=booking;
 IF NOT FOUND OR a.status NOT IN ('confirmed','pending') THEN RAISE EXCEPTION 'booking_unavailable'; END IF;
 IF a.starts_at>now() THEN RAISE EXCEPTION 'checkout_too_early'; END IF;
 SELECT b.shop_id,s.name INTO salon,salon_name FROM public.branches b JOIN public.shops s ON s.id=b.shop_id WHERE b.id=a.branch_id;
 base:=a.price_at_booking; curr:=a.booking_currency;
 IF base IS NULL THEN SELECT price,trim(currency) INTO base,curr FROM public.services WHERE id=a.service_id AND branch_id=a.branch_id; END IF;
 IF base IS NULL OR curr IS NULL OR base<0 OR base::text IN ('NaN','Infinity','-Infinity') THEN RAISE EXCEPTION 'missing_booking_price'; END IF;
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
 RETURN jsonb_build_object('base',base,'gross',gross,'discount',discount,'due',gross-discount,'currency',curr,'shop',salon_name,'shop_id',salon,'gift_id',actual_id,'gift_value',applied_value,'gift_offer',coalesce(offer,first_blocked),'complimentary_service',complimentary,'extras',extra_rows,'extra_options',options,'customer_booked',a.customer_booked);
END $$;

CREATE FUNCTION private.checkout_complete_v2(booking uuid,extras uuid[],redeem_service boolean,expected_due numeric,expected_discount numeric,expected_gift uuid,expected_gift_value numeric) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE a public.appointments; q jsonb; salon uuid; curr text; gross numeric; discount numeric; paid numeric; credit uuid; consumed numeric; policy private.reward_programs; visits int; reward numeric:=0; gift_expiry timestamptz; eligible boolean; gift_type text:='cash'; gift_name text; gift_service public.services; extra_rows jsonb; complimentary jsonb;
BEGIN
 IF NOT private.can_checkout(booking) THEN RAISE EXCEPTION 'forbidden'; END IF;
 SELECT * INTO a FROM public.appointments WHERE id=booking FOR UPDATE;
 IF NOT FOUND OR a.status NOT IN ('pending','confirmed') THEN RAISE EXCEPTION 'booking_unavailable'; END IF;
 IF a.booked_user_id IS NOT NULL THEN PERFORM 1 FROM public.profiles WHERE id=a.booked_user_id FOR UPDATE; END IF;
 q:=private.checkout_quote_v2(booking,extras,redeem_service); salon:=(q->>'shop_id')::uuid; curr:=q->>'currency'; gross:=(q->>'gross')::numeric; discount:=(q->>'discount')::numeric; paid:=(q->>'due')::numeric; credit:=(q->>'gift_id')::uuid;
 IF expected_due IS DISTINCT FROM paid OR expected_discount IS DISTINCT FROM discount OR expected_gift IS DISTINCT FROM credit OR expected_gift_value IS DISTINCT FROM (q->>'gift_value')::numeric THEN RAISE EXCEPTION 'checkout_quote_changed'; END IF;
 IF coalesce(redeem_service,false) AND (q->>'complimentary_service') IS NULL THEN RAISE EXCEPTION 'gift_not_eligible'; END IF;
 extra_rows:=q->'extras'; complimentary:=NULLIF(q->'complimentary_service','null'::jsonb);
 eligible:=a.customer_booked AND a.booked_user_id IS NOT NULL AND paid>0;
 IF eligible THEN SELECT * INTO policy FROM private.reward_programs WHERE shop_id=salon AND currency=curr FOR SHARE; eligible:=FOUND AND policy.enabled; END IF;
 INSERT INTO private.checkout_receipts(appointment_id,shop_id,customer_user_id,currency,gross,discount,paid,qualifies,completed_by,paid_extras,complimentary_service)
 VALUES(booking,salon,a.booked_user_id,curr,gross,discount,paid,eligible,auth.uid(),extra_rows,complimentary);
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
END $$;
-- Keep old checkout clients safe: no extras, no complimentary service confirmed.
CREATE OR REPLACE FUNCTION private.checkout_quote(booking uuid) RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path='' AS $$ SELECT private.checkout_quote_v2(booking,ARRAY[]::uuid[],false); $$;
CREATE OR REPLACE FUNCTION private.checkout_complete(booking uuid,expected_due numeric,expected_discount numeric) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE q jsonb; BEGIN q:=private.checkout_quote_v2(booking,ARRAY[]::uuid[],false);
 RETURN private.checkout_complete_v2(booking,ARRAY[]::uuid[],false,expected_due,expected_discount,(q->>'gift_id')::uuid,(q->>'gift_value')::numeric); END $$;
CREATE FUNCTION private.reward_wallet_v2() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT COALESCE(jsonb_agg(jsonb_build_object('id',c.id,'shop_id',c.shop_id,'shop',s.name,'currency',c.currency,'amount',c.amount,'remaining',c.remaining,'gift_kind',c.gift_kind,'service_name',c.gift_service_name,'min_invoice',c.min_invoice,'required_gross',greatest(c.min_invoice,c.amount),'awarded_at',c.awarded_at,'expires_at',c.expires_at,'seen',c.seen_at IS NOT NULL,'status',CASE WHEN c.remaining=0 THEN 'used' WHEN c.expires_at<=now() THEN 'expired' ELSE 'available' END) ORDER BY c.awarded_at DESC),'[]'::jsonb)
 FROM private.reward_credits c JOIN public.shops s ON s.id=c.shop_id WHERE auth.uid() IS NOT NULL AND c.customer_user_id=auth.uid();
$$;
CREATE OR REPLACE FUNCTION private.reward_wallet() RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT coalesce(jsonb_agg(x),'[]'::jsonb) FROM jsonb_array_elements(private.reward_wallet_v2()) x WHERE x->>'gift_kind'='cash';
$$;

CREATE FUNCTION public.reward_options(shop uuid,curr text) RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$ SELECT private.reward_options(shop,curr); $$;
REVOKE ALL ON FUNCTION private.reward_options(uuid,text),public.reward_options(uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.reward_options(uuid,text),public.reward_options(uuid,text) TO authenticated;

CREATE FUNCTION public.reward_save_v2(shop uuid,curr text,active boolean,kind text,reward numeric,visits int,days int,min_total numeric,gift_service uuid) RETURNS void LANGUAGE sql  SECURITY INVOKER SET search_path='' AS $$ SELECT private.reward_save_v2(shop,curr,active,kind,reward,visits,days,min_total,gift_service); $$;
REVOKE ALL ON FUNCTION private.reward_save_v2(uuid,text,boolean,text,numeric,int,int,numeric,uuid),public.reward_save_v2(uuid,text,boolean,text,numeric,int,int,numeric,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.reward_save_v2(uuid,text,boolean,text,numeric,int,int,numeric,uuid),public.reward_save_v2(uuid,text,boolean,text,numeric,int,int,numeric,uuid) TO authenticated;

CREATE FUNCTION public.checkout_quote_v2(booking uuid,extras uuid[],redeem_service boolean) RETURNS jsonb LANGUAGE sql  SECURITY INVOKER SET search_path='' AS $$ SELECT private.checkout_quote_v2(booking,extras,redeem_service); $$;
REVOKE ALL ON FUNCTION private.checkout_quote_v2(uuid,uuid[],boolean),public.checkout_quote_v2(uuid,uuid[],boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.checkout_quote_v2(uuid,uuid[],boolean),public.checkout_quote_v2(uuid,uuid[],boolean) TO authenticated;

CREATE FUNCTION public.checkout_complete_v2(booking uuid,extras uuid[],redeem_service boolean,expected_due numeric,expected_discount numeric,expected_gift uuid,expected_gift_value numeric) RETURNS jsonb LANGUAGE sql  SECURITY INVOKER SET search_path='' AS $$ SELECT private.checkout_complete_v2(booking,extras,redeem_service,expected_due,expected_discount,expected_gift,expected_gift_value); $$;
REVOKE ALL ON FUNCTION private.checkout_complete_v2(uuid,uuid[],boolean,numeric,numeric,uuid,numeric),public.checkout_complete_v2(uuid,uuid[],boolean,numeric,numeric,uuid,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.checkout_complete_v2(uuid,uuid[],boolean,numeric,numeric,uuid,numeric),public.checkout_complete_v2(uuid,uuid[],boolean,numeric,numeric,uuid,numeric) TO authenticated;

CREATE FUNCTION public.reward_wallet_v2() RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path='' AS $$ SELECT private.reward_wallet_v2(); $$;
REVOKE ALL ON FUNCTION private.reward_wallet_v2(),public.reward_wallet_v2() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION private.reward_wallet_v2(),public.reward_wallet_v2() TO authenticated;
