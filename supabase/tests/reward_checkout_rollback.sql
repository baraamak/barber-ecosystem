DO $qa$
DECLARE o uuid:=gen_random_uuid(); b uuid:=gen_random_uuid(); c uuid:=gen_random_uuid(); other uuid:=gen_random_uuid(); org uuid:=gen_random_uuid(); sh uuid:=gen_random_uuid(); br uuid:=gen_random_uuid(); svc uuid:=gen_random_uuid(); tok uuid; slot uuid; ap uuid; q jsonb; w jsonb; r jsonb:='{}'; t timestamptz:=now()+interval '1 hour';
BEGIN BEGIN
 INSERT INTO auth.users(id,email) SELECT x,x::text||'@example.invalid' FROM unnest(ARRAY[o,b,c,other]) x;
 INSERT INTO public.profiles(id,display_name,account_type) VALUES(o,'QA gift owner','shop_owner'),(b,'QA gift barber','barber'),(c,'QA gift customer','customer'),(other,'QA gift other','customer');
 SET LOCAL ROLE authenticated; PERFORM set_config('request.jwt.claim.sub',o::text,true);
 INSERT INTO public.organizations(id,name,ownership_type,created_by) VALUES(org,'QA gift organization','individual',o);
 INSERT INTO public.organization_members(organization_id,user_id,role) VALUES(org,o,'owner');
 INSERT INTO public.shops(id,organization_id,name) VALUES(sh,org,'QA gift salon');
 INSERT INTO public.branches(id,shop_id,name) VALUES(br,sh,'QA gift branch');
 INSERT INTO public.services(id,branch_id,name,duration_minutes,price,currency) VALUES(svc,br,'Hair',30,600,'TRY');
 PERFORM public.reward_save_v2(sh,'TRY',true,'fixed',200,1,30,500,NULL);
 r:=r||jsonb_build_object('policy',(public.reward_settings(sh)->0->>'value')::numeric=200);
 tok:=public.mobile_invite(br); PERFORM set_config('request.jwt.claim.sub',b::text,true); PERFORM public.mobile_join(tok);
 FOR i IN 1..4 LOOP
 PERFORM set_config('request.jwt.claim.sub',b::text,true); PERFORM public.mobile_offer(svc,t+make_interval(hours=>i)); SELECT id INTO slot FROM public.mobile_open_times() WHERE shop='QA gift salon';
 PERFORM set_config('request.jwt.claim.sub',c::text,true); PERFORM public.mobile_book(slot); SELECT id INTO ap FROM public.mobile_agenda();
 IF i=1 THEN r:=r||jsonb_build_object('no_premature_reward',jsonb_array_length(public.reward_wallet())=0); BEGIN PERFORM public.checkout_complete(ap,600,0); r:=r||jsonb_build_object('customer_denied',false); EXCEPTION WHEN raise_exception THEN r:=r||jsonb_build_object('customer_denied',SQLERRM='forbidden'); END; END IF;
 RESET ROLE; UPDATE public.appointments SET starts_at=now()-make_interval(hours=>i+1),ends_at=now()-make_interval(hours=>i+1)+interval '30 min' WHERE id=ap;
 SET LOCAL ROLE authenticated; PERFORM set_config('request.jwt.claim.sub',o::text,true);
 IF i=1 THEN BEGIN UPDATE public.appointments SET status='completed' WHERE id=ap; r:=r||jsonb_build_object('direct_complete_denied',false); EXCEPTION WHEN raise_exception THEN r:=r||jsonb_build_object('direct_complete_denied',SQLERRM='checkout_required'); END; END IF;
 IF i=3 THEN PERFORM public.reward_save_v2(sh,'TRY',true,'percent',10,2,15,500,NULL); END IF;
 PERFORM set_config('request.jwt.claim.sub',b::text,true); q:=public.checkout_quote(ap);
 r:=r||jsonb_build_object('due_'||i,(q->>'due')::numeric=CASE WHEN i=2 THEN 400 ELSE 600 END);
 q:=public.checkout_complete(ap,(q->>'due')::numeric,(q->>'discount')::numeric);
 r:=r||jsonb_build_object('reward_'||i,(q->>'reward')::numeric=CASE WHEN i<=2 THEN 200 WHEN i=3 THEN 0 ELSE 60 END);
 IF i=1 THEN BEGIN PERFORM public.checkout_complete(ap,600,0); r:=r||jsonb_build_object('repeat_denied',false); EXCEPTION WHEN raise_exception THEN r:=r||jsonb_build_object('repeat_denied',SQLERRM='booking_unavailable'); END; PERFORM set_config('request.jwt.claim.sub',c::text,true); w:=public.reward_wallet(); r:=r||jsonb_build_object('wallet_private_gift',jsonb_array_length(w)=1 AND (w->0->>'remaining')::numeric=200 AND (w->0->>'shop_id')::uuid=sh AND (w->0->>'expires_at')::timestamptz=now()+interval '30 days');PERFORM public.reward_seen((w->0->>'id')::uuid);r:=r||jsonb_build_object('ack',(public.reward_wallet()->0->>'seen')::boolean);PERFORM set_config('request.jwt.claim.sub',other::text,true);r:=r||jsonb_build_object('other_wallet_empty',jsonb_array_length(public.reward_wallet())=0); END IF;
 IF i=2 THEN RESET ROLE; UPDATE private.reward_credits SET awarded_at=now()-interval '32 days',expires_at=now()-interval '2 days' WHERE customer_user_id=c AND remaining>0; SET LOCAL ROLE authenticated; END IF;
 END LOOP;
 RESET ROLE; RAISE SQLSTATE 'Z0001';
 EXCEPTION WHEN SQLSTATE 'Z0001' THEN NULL; WHEN OTHERS THEN r:=r||jsonb_build_object('unexpected_error',SQLSTATE||': '||SQLERRM); END;
 PERFORM set_config('barber.reward_test',r::text,true);
END $qa$;
SELECT current_setting('barber.reward_test',true)::jsonb as reward_test;