DO $test$
DECLARE
  owner_a uuid:=gen_random_uuid(); owner_b uuid:=gen_random_uuid(); barber_a uuid:=gen_random_uuid(); barber_b uuid:=gen_random_uuid(); cust_a uuid:=gen_random_uuid(); cust_b uuid:=gen_random_uuid();
  org_a uuid:=gen_random_uuid(); org_b uuid:=gen_random_uuid(); shop_a uuid:=gen_random_uuid(); shop_b uuid:=gen_random_uuid(); branch_a uuid:=gen_random_uuid(); branch_b uuid:=gen_random_uuid(); srv_a uuid:=gen_random_uuid(); srv_b uuid:=gen_random_uuid(); client_a uuid:=gen_random_uuid(); client_b uuid:=gen_random_uuid(); linked_b uuid:=gen_random_uuid();
  invite_a uuid; invite_b uuid; slot_a uuid; slot_b uuid; booking_a uuid; count_rows integer; report jsonb:='{}'::jsonb; start_a timestamptz:=now()+interval '40 minutes'; start_b timestamptz:=now()+interval '3 hours';
BEGIN
 BEGIN
  INSERT INTO auth.users(id,email) VALUES (owner_a,owner_a::text||'@example.invalid'),(owner_b,owner_b::text||'@example.invalid'),(barber_a,barber_a::text||'@example.invalid'),(barber_b,barber_b::text||'@example.invalid'),(cust_a,cust_a::text||'@example.invalid'),(cust_b,cust_b::text||'@example.invalid');
  INSERT INTO public.profiles(id,display_name,account_type) VALUES(owner_a,'QA owner A','shop_owner'),(owner_b,'QA owner B','shop_owner'),(barber_a,'QA barber A','barber'),(barber_b,'QA barber B','barber'),(cust_a,'QA customer A','customer'),(cust_b,'QA customer B','customer');
  SET LOCAL ROLE authenticated;
  PERFORM set_config('request.jwt.claim.sub',owner_a::text,true);
  INSERT INTO public.organizations(id,name,ownership_type,created_by) VALUES(org_a,'QA organization A','individual',owner_a);
  INSERT INTO public.organization_members(organization_id,user_id,role) VALUES(org_a,owner_a,'owner');
  INSERT INTO public.shops(id,organization_id,name) VALUES(shop_a,org_a,'QA shop A');
  INSERT INTO public.branches(id,shop_id,name,city) VALUES(branch_a,shop_a,'QA branch A','QA city');
  INSERT INTO public.services(id,branch_id,name,duration_minutes,price) VALUES(srv_a,branch_a,'QA hair',30,100);
  INSERT INTO public.customers(id,branch_id,user_id,display_name,loyalty_points) VALUES(client_a,branch_a,cust_a,'QA Customer A',5);
  SELECT public.mobile_invite(branch_a) INTO invite_a;
  report:=report||jsonb_build_object('owner_a_onboarding',true);
  PERFORM set_config('request.jwt.claim.sub',owner_b::text,true);
  INSERT INTO public.organizations(id,name,ownership_type,created_by) VALUES(org_b,'QA organization B','individual',owner_b);
  INSERT INTO public.organization_members(organization_id,user_id,role) VALUES(org_b,owner_b,'owner');
  INSERT INTO public.shops(id,organization_id,name) VALUES(shop_b,org_b,'QA shop B');
  INSERT INTO public.branches(id,shop_id,name,city) VALUES(branch_b,shop_b,'QA branch B','QA city');
  INSERT INTO public.services(id,branch_id,name,duration_minutes,price) VALUES(srv_b,branch_b,'QA beard',20,150);
  INSERT INTO public.customers(id,branch_id,user_id,display_name) VALUES(client_b,branch_b,cust_b,'QA Customer B'),(linked_b,branch_b,cust_a,'QA Customer A');
  SELECT public.mobile_invite(branch_b) INTO invite_b;
  report:=report||jsonb_build_object('owner_b_onboarding',true);
  SELECT count(*) INTO count_rows FROM public.organizations WHERE id=org_a;
  report:=report||jsonb_build_object('cross_org_hidden',count_rows=0);
  BEGIN
   PERFORM public.mobile_invite(branch_a);
   report:=report||jsonb_build_object('cross_org_invitation_rejected',false);
  EXCEPTION WHEN raise_exception THEN report:=report||jsonb_build_object('cross_org_invitation_rejected',SQLERRM='forbidden'); END;
  PERFORM set_config('request.jwt.claim.sub',barber_a::text,true);
  PERFORM public.mobile_join(invite_a);
  BEGIN
   PERFORM public.mobile_join(invite_a);
   report:=report||jsonb_build_object('invite_one_use',false);
  EXCEPTION WHEN raise_exception THEN report:=report||jsonb_build_object('invite_one_use',SQLERRM='invalid_invite'); END;
  PERFORM public.mobile_offer(srv_a,start_a);
  BEGIN
   PERFORM public.mobile_offer(srv_b,start_b);
   report:=report||jsonb_build_object('barber_other_branch_rejected',false);
  EXCEPTION WHEN raise_exception THEN report:=report||jsonb_build_object('barber_other_branch_rejected',SQLERRM='invalid_offer'); END;
  PERFORM set_config('request.jwt.claim.sub',barber_b::text,true);
  PERFORM public.mobile_join(invite_b);
  PERFORM public.mobile_offer(srv_b,start_b);
  SELECT id INTO slot_b FROM public.mobile_open_times() WHERE shop='QA shop B' AND starts_at=start_b;
  PERFORM set_config('request.jwt.claim.sub',cust_a::text,true);
  SELECT id INTO slot_a FROM public.mobile_open_times() WHERE shop='QA shop A' AND starts_at=start_a;
  PERFORM public.mobile_book(slot_a);
  SELECT id INTO booking_a FROM public.mobile_agenda() WHERE starts_at=start_a;
  report:=report||jsonb_build_object('customer_booked',booking_a is not null);
  BEGIN
   PERFORM public.mobile_book(slot_b);
   report:=report||jsonb_build_object('customer_second_booking_rejected',false);
  EXCEPTION WHEN raise_exception THEN report:=report||jsonb_build_object('customer_second_booking_rejected',SQLERRM='active_booking'); END;
  PERFORM set_config('request.jwt.claim.sub',cust_b::text,true);
  SELECT count(*) INTO count_rows FROM public.mobile_agenda() WHERE id=booking_a;
  report:=report||jsonb_build_object('other_customer_agenda_hidden',count_rows=0);
  BEGIN
   PERFORM public.mobile_cancel(booking_a,true);
   report:=report||jsonb_build_object('other_customer_cancel_rejected',false);
  EXCEPTION WHEN raise_exception THEN report:=report||jsonb_build_object('other_customer_cancel_rejected',SQLERRM='booking_unavailable'); END;
  PERFORM set_config('request.jwt.claim.sub',barber_a::text,true);
  SELECT count(*) INTO count_rows FROM public.mobile_agenda() WHERE id=booking_a AND counterpart='QA Customer A';
  report:=report||jsonb_build_object('barber_agenda_has_customer_name',count_rows=1);
  PERFORM set_config('request.jwt.claim.sub',barber_b::text,true);
  SELECT count(*) INTO count_rows FROM public.mobile_agenda() WHERE id=booking_a;
  report:=report||jsonb_build_object('other_barber_agenda_hidden',count_rows=0);
  PERFORM set_config('request.jwt.claim.sub',owner_b::text,true);
  UPDATE public.appointments SET status='cancelled' WHERE id=booking_a;
  GET DIAGNOSTICS count_rows=ROW_COUNT;
  report:=report||jsonb_build_object('other_owner_update_hidden',count_rows=0);
  -- A direct manager insert must not create a second active booking for a linked account.
  BEGIN
    INSERT INTO public.appointments(branch_id,customer_id,service_id,barber_user_id,starts_at,ends_at,status) VALUES(branch_b,linked_b,srv_b,barber_b,start_b,start_b+interval '20 minutes','confirmed');
    report:=report||jsonb_build_object('manager_duplicate_rejected',false);
    RAISE SQLSTATE 'Z0002';
  EXCEPTION WHEN SQLSTATE 'Z0002' THEN NULL; WHEN unique_violation THEN report:=report||jsonb_build_object('manager_duplicate_rejected',true); END;
  -- Cross-branch foreign IDs must be rejected, even if the target branch is owned by this manager.
  BEGIN
    INSERT INTO public.appointments(branch_id,customer_id,service_id,starts_at,ends_at,status) VALUES(branch_b,client_a,srv_a,start_b,start_b+interval '20 minutes','completed');
    report:=report||jsonb_build_object('manager_cross_branch_id_rejected',false);
    RAISE SQLSTATE 'Z0002';
  EXCEPTION WHEN SQLSTATE 'Z0002' THEN NULL; WHEN check_violation THEN report:=report||jsonb_build_object('manager_cross_branch_id_rejected',SQLERRM='appointment_customer_branch_mismatch'); END;
  -- A service and an assigned barber must belong to the booking branch.
  BEGIN
    INSERT INTO public.appointments(branch_id,customer_id,service_id,starts_at,ends_at,status) VALUES(branch_b,client_b,srv_a,start_b,start_b+interval '20 minutes','confirmed');
    report:=report||jsonb_build_object('manager_wrong_service_rejected',false);
    RAISE SQLSTATE 'Z0002';
  EXCEPTION WHEN SQLSTATE 'Z0002' THEN NULL; WHEN check_violation THEN report:=report||jsonb_build_object('manager_wrong_service_rejected',SQLERRM='appointment_service_branch_mismatch'); END;
  BEGIN
    INSERT INTO public.appointments(branch_id,customer_id,service_id,barber_user_id,starts_at,ends_at,status) VALUES(branch_b,client_b,srv_b,barber_a,start_b,start_b+interval '20 minutes','confirmed');
    report:=report||jsonb_build_object('manager_wrong_barber_rejected',false);
    RAISE SQLSTATE 'Z0002';
  EXCEPTION WHEN SQLSTATE 'Z0002' THEN NULL; WHEN check_violation THEN report:=report||jsonb_build_object('manager_wrong_barber_rejected',SQLERRM='appointment_barber_not_assigned'); END;
  -- The API cannot spoof the derived account to bypass the new index.
  BEGIN
    INSERT INTO public.appointments(branch_id,customer_id,service_id,barber_user_id,starts_at,ends_at,status,booked_user_id) VALUES(branch_b,linked_b,srv_b,barber_b,start_b,start_b+interval '20 minutes','confirmed',cust_b);
    report:=report||jsonb_build_object('manager_spoofed_account_rejected',false);
    RAISE SQLSTATE 'Z0002';
  EXCEPTION WHEN SQLSTATE 'Z0002' THEN NULL; WHEN unique_violation THEN report:=report||jsonb_build_object('manager_spoofed_account_rejected',true); END;
  PERFORM set_config('request.jwt.claim.sub',owner_a::text,true);
  BEGIN
    UPDATE public.customers SET user_id=null WHERE id=client_a;
    report:=report||jsonb_build_object('manager_unlink_existing_booking_rejected',false);
    RAISE SQLSTATE 'Z0002';
  EXCEPTION WHEN SQLSTATE 'Z0002' THEN NULL; WHEN check_violation THEN report:=report||jsonb_build_object('manager_unlink_existing_booking_rejected',SQLERRM='customer_with_bookings_cannot_change_link'); WHEN insufficient_privilege THEN report:=report||jsonb_build_object('manager_unlink_existing_booking_rejected',true); END;
  PERFORM set_config('request.jwt.claim.sub',owner_b::text,true);
  BEGIN
    INSERT INTO public.appointments(branch_id,customer_id,service_id,barber_user_id,starts_at,ends_at,status) VALUES(branch_b,linked_b,srv_b,barber_b,start_b,start_b+interval '20 minutes','completed');
    UPDATE public.appointments SET status='confirmed' WHERE branch_id=branch_b AND customer_id=linked_b AND starts_at=start_b AND status='completed';
    report:=report||jsonb_build_object('manager_reactivation_duplicate_rejected',false);
    RAISE SQLSTATE 'Z0002';
  EXCEPTION WHEN SQLSTATE 'Z0002' THEN NULL; WHEN unique_violation THEN report:=report||jsonb_build_object('manager_reactivation_duplicate_rejected',true); END;
  PERFORM set_config('request.jwt.claim.sub',cust_a::text,true);
  BEGIN
   PERFORM public.mobile_cancel(booking_a,false);
   report:=report||jsonb_build_object('late_confirmation_required',false);
  EXCEPTION WHEN raise_exception THEN report:=report||jsonb_build_object('late_confirmation_required',SQLERRM='late_confirmation'); END;
  PERFORM public.mobile_cancel(booking_a,true);
  SELECT loyalty_points INTO count_rows FROM public.customers WHERE id=client_a;
  report:=report||jsonb_build_object('late_fee_one_point',count_rows=4);
  PERFORM public.mobile_book(slot_b);
  SELECT count(*) INTO count_rows FROM public.mobile_agenda() WHERE starts_at=start_b;
  report:=report||jsonb_build_object('rebooking_after_cancel',count_rows=1);
  SELECT id INTO slot_b FROM public.mobile_agenda() WHERE starts_at=start_b;
  PERFORM set_config('request.jwt.claim.sub',owner_b::text,true);
  UPDATE public.appointments SET status='cancelled',cancelled_by=owner_b,cancelled_at=now() WHERE id=slot_b;
  GET DIAGNOSTICS count_rows=ROW_COUNT;
  report:=report||jsonb_build_object('owner_cancels_own_booking',count_rows=1);
  PERFORM set_config('request.jwt.claim.sub',owner_a::text,true);
  SELECT count(*) INTO count_rows FROM public.appointments WHERE id=booking_a AND status='cancelled';
  report:=report||jsonb_build_object('owner_sees_cancelled',count_rows=1);
  RESET ROLE;
  RAISE SQLSTATE 'Z0001';
 EXCEPTION WHEN SQLSTATE 'Z0001' THEN
  -- PostgreSQL rolls all fixture rows and role settings back with this subtransaction.
  NULL;
 WHEN OTHERS THEN
  report:=report||jsonb_build_object('unexpected_error',SQLSTATE||': '||SQLERRM);
 END;
 PERFORM set_config('barber.qa_report',report::text,true);
END $test$;
SELECT current_setting('barber.qa_report',true)::jsonb AS test_report;