-- Execute in an isolated transaction and ROLLBACK.
insert into auth.users (id,email) values
 ('8bd10000-0000-4000-8000-000000000001','beta11-owner@example.invalid'),
 ('8bd10000-0000-4000-8000-000000000002','beta11-customer@example.invalid'),
 ('8bd10000-0000-4000-8000-000000000003','beta11-barber@example.invalid'),
 ('8bd10000-0000-4000-8000-000000000004','beta11-other@example.invalid');
insert into public.profiles(id,display_name,account_type) values
 ('8bd10000-0000-4000-8000-000000000001','Owner','shop_owner'),
 ('8bd10000-0000-4000-8000-000000000002','Customer','customer'),
 ('8bd10000-0000-4000-8000-000000000003','Barber','barber'),
 ('8bd10000-0000-4000-8000-000000000004','Other','shop_owner') on conflict(id) do update set account_type=excluded.account_type,display_name=excluded.display_name;
insert into public.organizations(id,name,ownership_type,created_by) values
 ('8bd20000-0000-4000-8000-000000000001','Org A','individual','8bd10000-0000-4000-8000-000000000001'),
 ('8bd20000-0000-4000-8000-000000000002','Org B','individual','8bd10000-0000-4000-8000-000000000004');
insert into public.organization_members(organization_id,user_id,role) values
 ('8bd20000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000001','owner'),
 ('8bd20000-0000-4000-8000-000000000002','8bd10000-0000-4000-8000-000000000004','owner') on conflict do nothing;
insert into public.shops(id,organization_id,name) values
 ('8bd30000-0000-4000-8000-000000000001','8bd20000-0000-4000-8000-000000000001','QR test Same'),
 ('8bd30000-0000-4000-8000-000000000002','8bd20000-0000-4000-8000-000000000002','QR test Same');
insert into public.branches(id,shop_id,name,city,address,is_active) values
 ('8bd40000-0000-4000-8000-000000000001','8bd30000-0000-4000-8000-000000000001','A','Istanbul','Public address',true),
 ('8bd40000-0000-4000-8000-000000000002','8bd30000-0000-4000-8000-000000000002','B','Damascus','Other address',true),
 ('8bd40000-0000-4000-8000-000000000003','8bd30000-0000-4000-8000-000000000001','Inactive','Istanbul','Hidden address',false);
insert into public.services(id,branch_id,name,duration_minutes,price,currency,is_active) values
 ('8bd50000-0000-4000-8000-000000000001','8bd40000-0000-4000-8000-000000000001','Haircut',30,1000,'TRY',true),
 ('8bd50000-0000-4000-8000-000000000002','8bd40000-0000-4000-8000-000000000002','Haircut',30,800,'TRY',true),
 ('8bd50000-0000-4000-8000-000000000003','8bd40000-0000-4000-8000-000000000001','Hidden service',30,1000,'TRY',false);
insert into public.branch_barbers(branch_id,barber_user_id,is_active) values
 ('8bd40000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003',true),
 ('8bd40000-0000-4000-8000-000000000002','8bd10000-0000-4000-8000-000000000003',true);
insert into public.offered_times(id,service_id,barber_id,starts_at) values
 ('8bd60000-0000-4000-8000-000000000001','8bd50000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003',now()+interval '1 day'),
 ('8bd60000-0000-4000-8000-000000000002','8bd50000-0000-4000-8000-000000000002','8bd10000-0000-4000-8000-000000000003',now()+interval '2 days');

update public.shops set public_listing=true,public_page_enabled=true where id='8bd30000-0000-4000-8000-000000000001';
update public.branches set latitude=41.02,longitude=28.98 where id='8bd40000-0000-4000-8000-000000000001';
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ begin
 perform public.booking_offer_start('8bd40000-0000-4000-8000-000000000001','first_visit',20,7);
 perform public.local_ad_start('8bd40000-0000-4000-8000-000000000001','placement',2,7);
 perform public.booking_offer_start('8bd40000-0000-4000-8000-000000000001','quiet_hours',10,7,0,24,'Europe/Istanbul');
 begin perform public.booking_offer_start('8bd40000-0000-4000-8000-000000000002','first_visit',20,7);
 raise exception 'cross-shop'; exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
 begin perform public.booking_offer_start('8bd40000-0000-4000-8000-000000000001','quiet_hours',20,7,22,10,'Europe/Istanbul');
 raise exception 'invalid hours'; exception when others then if sqlerrm<>'invalid_offer_campaign' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
do $$ declare r record; ad uuid; viewer uuid:='8bd80000-0000-4000-8000-000000000001';begin
 if public.marketing_preference() then raise exception 'opt in default';end if;
 if not public.marketing_preference(true) or public.marketing_preference(false) then raise exception 'consent';end if;
 if jsonb_array_length(public.booking_offer_settings()->'campaigns')<>0 then raise exception 'customer sees campaigns';end if;
 select * into r from public.customer_offer_slots('8bd30000-0000-4000-8000-000000000001',null) where id='8bd60000-0000-4000-8000-000000000001';
 if r.price<>800 or r.regular_price<>1000 or r.offer_kind<>'first_visit' then raise exception 'first offer %',row_to_json(r);end if;
 begin perform public.mobile_book_with_offer(r.id,1,r.offer_id);
 raise exception 'forged price';exception when others then if sqlerrm<>'offer_quote_changed' then raise;end if;end;
 ad:=(public.local_ad_search('',41.02,28.98,2,viewer)->0->>'campaign_id')::uuid;
 perform public.local_ad_click(ad,viewer);
 perform public.mobile_book_with_offer(r.id,800,r.offer_id,ad,viewer);
end $$;
reset role;
do $$ begin
 if (select count(*) from private.booking_offer_uses)<>1 or (select count(*) from private.local_ad_bookings)<>1 then raise exception 'missing booking attribution';end if;
end $$;
-- Stop the campaign after booking and move the appointment into the past to simulate checkout.
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ begin perform public.booking_offer_stop((select (j->>'id')::uuid from jsonb_array_elements(public.booking_offer_settings()->'campaigns') j where j->>'kind'='first_visit'));end $$;
reset role;
update public.appointments set starts_at=now()-interval '1 hour',ends_at=now()-interval '30 minutes' where customer_booked;
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000003',true);
do $$ declare book uuid; q jsonb;begin
 select a.id into book from public.mobile_agenda() a limit 1;
 -- Past appointments may be absent from agenda; get the actual barber's appointment using its allowed scope.
 if book is null then select id into book from public.appointments where customer_booked limit 1;end if;
 q:=public.checkout_quote_v2(book,array[]::uuid[],false);
 if (q->>'base')::numeric<>800 or (q->>'regular_base')::numeric<>1000 or (q->>'promotion_discount')::numeric<>200 then raise exception 'locked offer %',q;end if;
 perform public.checkout_complete_v2(book,array[]::uuid[],false,800,0,null,0);
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ begin
 if not exists(select 1 from jsonb_array_elements(public.local_ad_settings()->'campaigns') j where (j->>'completed')::int=1) then raise exception 'local ad completion metric';end if;
 if not exists(select 1 from jsonb_array_elements(public.booking_offer_settings()->'campaigns') j where j->>'kind'='first_visit' and (j->>'completed')::int=1) then raise exception 'completion metric';end if;
 perform public.booking_offer_start('8bd40000-0000-4000-8000-000000000001','first_visit',50,7);
 perform public.booking_offer_start('8bd40000-0000-4000-8000-000000000001','return_20',30,7);
 perform public.booking_offer_start('8bd40000-0000-4000-8000-000000000001','return_30',40,7);
end $$;
reset role;
insert into public.offered_times(id,service_id,barber_id,starts_at) values ('8bd60000-0000-4000-8000-000000000003','8bd50000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003',now()+interval '1 day');
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
do $$ declare r record;begin
 select * into r from public.customer_offer_slots('8bd30000-0000-4000-8000-000000000001',null);
 if r.offer_kind<>'quiet_hours' or r.price<>900 then raise exception 'recent customer got first/return offer %',row_to_json(r);end if;
end $$;
reset role;
update private.checkout_receipts set completed_at=now()-interval '21 days';
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
do $$ declare r record;begin
 select * into r from public.customer_offer_slots('8bd30000-0000-4000-8000-000000000001',null);
 if r.offer_kind<>'return_20' or r.price<>700 then raise exception 'return eligibility %',row_to_json(r);end if;
end $$;
reset role;
update private.checkout_receipts set completed_at=now()-interval '31 days';
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
do $$ declare r record;begin
 select * into r from public.customer_offer_slots('8bd30000-0000-4000-8000-000000000001',null);
 if r.offer_kind<>'return_30' or r.price<>600 then raise exception 'return30 eligibility';end if;
end $$;
reset role;
do $$ begin
 if has_function_privilege('anon','public.customer_offer_slots(uuid,uuid)','execute') or has_table_privilege('authenticated','private.booking_offer_uses','select') then raise exception 'scope leak';end if;
end $$;
select 'PASS: targeted eligibility, best discount, consent, locked price, forged price, cross-tenant permission, completed receipt conversion' result;
