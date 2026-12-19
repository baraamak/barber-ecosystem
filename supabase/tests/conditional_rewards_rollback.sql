DO $qa$
DECLARE o uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); other uuid:=gen_random_uuid(); org uuid:=gen_random_uuid(); sh uuid:=gen_random_uuid(); br uuid:=gen_random_uuid(); hair uuid:=gen_random_uuid(); small uuid:=gen_random_uuid(); exact uuid:=gen_random_uuid(); large uuid:=gen_random_uuid(); beard uuid:=gen_random_uuid(); massage uuid:=gen_random_uuid(); mid uuid:=gen_random_uuid(); tok uuid; slot uuid; ap uuid; svc uuid; extras uuid[]; use_service boolean; q jsonb; w jsonb; result jsonb; r jsonb:='{}'; t timestamptz:=now()+interval '1 hour';
BEGIN BEGIN
 INSERT INTO auth.users(id,email) SELECT x,x::text||'@example.invalid' FROM unnest(ARRAY[o,b,c,other]) x;
 INSERT INTO public.profiles(id,display_name,account_type) VALUES(o,'QA gift owner','shop_owner'),(b,'QA gift barber','barber'),(c,'QA gift customer','customer'),(other,'QA other customer','customer');
 SET LOCAL ROLE authenticated; PERFORM set_config('request.jwt.claim.sub',o::text,true);
 INSERT INTO public.organizations(id,name,ownership_type,created_by) VALUES(org,'QA condition org','individual',o);
 INSERT INTO public.organization_members(organization_id,user_id,role) VALUES(org,o,'owner');
 INSERT INTO public.shops(id,organization_id,name) VALUES(sh,org,'QA condition salon');
 INSERT INTO public.branches(id,shop_id,name) VALUES(br,sh,'QA condition branch');
 INSERT INTO public.services(id,branch_id,name,duration_minutes,price,currency) VALUES(hair,br,'Hair',30,600,'TRY'),(small,br,'Blow dry',15,200,'TRY'),(exact,br,'Premium',30,800,'TRY'),(large,br,'Deluxe',30,1200,'TRY'),(beard,br,'Beard',20,400,'TRY'),(massage,br,'Massage',15,250,'TRY'),(mid,br,'Middle',20,500,'TRY');
 PERFORM public.reward_save_v2(sh,'TRY',true,'fixed',200,1,30,800,NULL);
 r:=r||jsonb_build_object('policy_minimum',(public.reward_settings(sh)->0->>'min_invoice')::numeric=800,'service_options',jsonb_array_length(public.reward_options(sh,'TRY'))=7);
 tok:=public.mobile_invite(br); PERFORM set_config('request.jwt.claim.sub',b::text,true); PERFORM public.mobile_join(tok);
 FOR i IN 1..11 LOOP
 PERFORM set_config('request.jwt.claim.sub',o::text,true);
 IF i=2 THEN PERFORM public.reward_save_v2(sh,'TRY',false,'fixed',200,1,30,100,NULL); END IF;
 IF i=5 THEN PERFORM public.reward_save_v2(sh,'TRY',true,'service',0,1,30,800,massage); END IF;
 IF i=6 THEN PERFORM public.reward_save_v2(sh,'TRY',false,'service',0,1,30,800,massage); END IF;
 IF i=9 THEN PERFORM public.reward_save_v2(sh,'TRY',true,'fixed',500,1,30,100,NULL); END IF;
 IF i=10 THEN PERFORM public.reward_save_v2(sh,'TRY',false,'fixed',500,1,30,100,NULL); END IF;
 svc:=CASE WHEN i IN (2,6) THEN small WHEN i=3 THEN exact WHEN i=7 THEN large WHEN i=10 THEN mid ELSE hair END;
 extras:=CASE WHEN i IN (4,8) THEN ARRAY[beard] ELSE ARRAY[]::uuid[] END; use_service:=i=8;
 PERFORM set_config('request.jwt.claim.sub',b::text,true); PERFORM public.mobile_offer(svc,t+make_interval(hours=>i)); SELECT id INTO slot FROM public.mobile_open_times() WHERE shop='QA condition salon';
 PERFORM set_config('request.jwt.claim.sub',c::text,true); PERFORM public.mobile_book(slot); SELECT id INTO ap FROM public.mobile_agenda();
 RESET ROLE; UPDATE public.appointments SET starts_at=now()-make_interval(hours=>i+1),ends_at=now()-make_interval(hours=>i+1)+interval '30 min' WHERE id=ap;
 SET LOCAL ROLE authenticated; PERFORM set_config('request.jwt.claim.sub',b::text,true);
 q:=public.checkout_quote_v2(ap,extras,use_service);
 IF i=2 THEN
  r:=r||jsonb_build_object('cheap_blowdry_blocked',(q->>'due')::numeric=200 AND q->'gift_offer'->>'reason'='invoice_too_low','snapshot_minimum',(q->'gift_offer'->>'min_invoice')::numeric=800,'legacy_blocked',(public.checkout_quote(ap)->>'discount')::numeric=0);
 END IF;
 IF i=3 THEN r:=r||jsonb_build_object('exactly_800_blocked',(q->>'discount')::numeric=0); END IF;
 IF i=4 THEN r:=r||jsonb_build_object('cash_1000_minus_200',(q->>'gross')::numeric=1000 AND (q->>'discount')::numeric=200 AND (q->>'due')::numeric=800 AND jsonb_array_length(q->'extras')=1); END IF;
 IF i=6 THEN r:=r||jsonb_build_object('service_below_threshold',q->'gift_offer'->>'reason'='invoice_too_low' AND q->>'gift_id' IS NULL); END IF;
 IF i=7 THEN r:=r||jsonb_build_object('gift_service_requires_confirmation',(q->'gift_offer'->>'eligible')::boolean AND q->>'gift_id' IS NULL AND (q->>'due')::numeric=1200,'legacy_service_not_cash',(public.checkout_quote(ap)->>'discount')::numeric=0); END IF;
 IF i=8 THEN
  r:=r||jsonb_build_object('free_service_excluded_from_invoice',(q->>'gross')::numeric=1000 AND (q->>'due')::numeric=1000 AND (q->>'discount')::numeric=0 AND q->'complimentary_service'->>'name'='Massage' AND (q->>'gift_value')::numeric=250);
  BEGIN PERFORM public.checkout_quote_v2(ap,ARRAY[beard,beard],false);r:=r||jsonb_build_object('duplicate_extras_denied',false);EXCEPTION WHEN raise_exception THEN r:=r||jsonb_build_object('duplicate_extras_denied',SQLERRM='invalid_paid_extras');END;
  BEGIN PERFORM public.checkout_quote_v2(ap,ARRAY[gen_random_uuid()],false);r:=r||jsonb_build_object('foreign_extras_denied',false);EXCEPTION WHEN raise_exception THEN r:=r||jsonb_build_object('foreign_extras_denied',SQLERRM='invalid_paid_extras');END;
  result:=public.checkout_quote_v2(ap,ARRAY[beard,massage],true);r:=r||jsonb_build_object('service_cannot_be_paid_and_free',result->>'gift_id' IS NULL AND result->'gift_offer'->>'reason'='service_unavailable');
  BEGIN PERFORM public.checkout_complete_v2(ap,extras,true,1000,0,NULL,0);r:=r||jsonb_build_object('stale_gift_denied',false);EXCEPTION WHEN raise_exception THEN r:=r||jsonb_build_object('stale_gift_denied',SQLERRM='checkout_quote_changed');END;
 END IF;
 IF i=10 THEN r:=r||jsonb_build_object('invoice_must_exceed_gift_value',(q->>'discount')::numeric=0 AND (q->'gift_offer'->>'required_gross')::numeric=500); END IF;
 IF i=11 THEN r:=r||jsonb_build_object('invoice_600_gift_500_pay_100',(q->>'due')::numeric=100); END IF;
 result:=public.checkout_complete_v2(ap,extras,use_service,(q->>'due')::numeric,(q->>'discount')::numeric,(q->>'gift_id')::uuid,(q->>'gift_value')::numeric);
 IF i=1 THEN r:=r||jsonb_build_object('cash_gift_200',(result->>'reward')::numeric=200); END IF;
 IF i=5 THEN r:=r||jsonb_build_object('service_gift_issued',result->>'reward_kind'='service' AND result->>'reward_service'='Massage'); PERFORM set_config('request.jwt.claim.sub',c::text,true); w:=public.reward_wallet_v2(); r:=r||jsonb_build_object('service_wallet',EXISTS(SELECT 1 FROM jsonb_array_elements(w) x WHERE x->>'gift_kind'='service' AND x->>'service_name'='Massage' AND (x->>'min_invoice')::numeric=800));PERFORM set_config('request.jwt.claim.sub',other::text,true);r:=r||jsonb_build_object('wallet_isolated',jsonb_array_length(public.reward_wallet_v2())=0); END IF;
 IF i=8 THEN
  PERFORM set_config('request.jwt.claim.sub',c::text,true);w:=public.reward_wallet_v2();r:=r||jsonb_build_object('service_redeemed_once',EXISTS(SELECT 1 FROM jsonb_array_elements(w) x WHERE x->>'gift_kind'='service' AND x->>'status'='used'));
  RESET ROLE; r:=r||jsonb_build_object('receipt_has_complimentary_line',EXISTS(SELECT 1 FROM private.checkout_receipts x WHERE x.appointment_id=ap AND x.complimentary_service->>'name'='Massage' AND x.gross=1000 AND x.paid=1000)); SET LOCAL ROLE authenticated;
 END IF;
 END LOOP;
 RESET ROLE; RAISE SQLSTATE 'Z0001';
 EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL; WHEN OTHERS THEN r:=r||jsonb_build_object('unexpected_error',SQLSTATE||': '||SQLERRM); END;
 PERFORM set_config('barber.condition_test',r::text,true);
END $qa$;
SELECT current_setting('barber.condition_test',true)::jsonb as condition_test;