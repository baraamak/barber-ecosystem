-- Execute in an isolated transaction and ROLLBACK.
insert into auth.users (id,email) values
 ('8bd10000-0000-4000-8000-000000000001','beta11-owner@example.invalid'),
 ('8bd10000-0000-4000-8000-000000000002','beta11-customer@example.invalid'),
 ('8bd10000-0000-4000-8000-000000000003','beta11-barber@example.invalid'),
 ('8bd10000-0000-4000-8000-000000000004','beta11-other@example.invalid');
insert into auth.users(id,email,email_confirmed_at) values
 ('8bd10000-0000-4000-8000-000000000005','cashier@example.invalid',now()),
 ('8bd10000-0000-4000-8000-000000000006','wrong@example.invalid',now());
insert into public.profiles(id,display_name,account_type) values
 ('8bd10000-0000-4000-8000-000000000005','Cashier','cashier'),
 ('8bd10000-0000-4000-8000-000000000006','Wrong cashier','cashier');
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
 ('8bd30000-0000-4000-8000-000000000001','8bd20000-0000-4000-8000-000000000001','Operations test'),
 ('8bd30000-0000-4000-8000-000000000002','8bd20000-0000-4000-8000-000000000002','Operations test');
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

update public.shops set public_listing=true;
insert into public.customers(id,branch_id,user_id,display_name,phone) values
 ('8bd70000-0000-4000-8000-000000000001','8bd40000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000002','Private customer','555-secret'),
 ('8bd70000-0000-4000-8000-000000000002','8bd40000-0000-4000-8000-000000000002',null,'Other private customer','555-other');
insert into public.appointments(id,branch_id,customer_id,barber_user_id,service_id,starts_at,ends_at,status,price_at_booking,booking_currency) values
 ('8bd80000-0000-4000-8000-000000000001','8bd40000-0000-4000-8000-000000000001','8bd70000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003','8bd50000-0000-4000-8000-000000000001',now()-interval '20 min',now()+interval '10 min','confirmed',1000,'TRY'),
 ('8bd80000-0000-4000-8000-000000000002','8bd40000-0000-4000-8000-000000000002','8bd70000-0000-4000-8000-000000000002','8bd10000-0000-4000-8000-000000000003','8bd50000-0000-4000-8000-000000000002',now()+interval '2 hours',now()+interval '2 hours 30 min','confirmed',800,'TRY');
insert into private.checkout_receipts(appointment_id,shop_id,customer_user_id,currency,gross,discount,paid,qualifies,completed_at,completed_by) values
 ('8bd80000-0000-4000-8000-000000000001','8bd30000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000002','TRY',1000,200,800,true,now(),'8bd10000-0000-4000-8000-000000000003');
update public.appointments set status='completed' where id='8bd80000-0000-4000-8000-000000000001';
insert into public.offered_times(id,service_id,barber_id,starts_at) values
 ('8bd60000-0000-4000-8000-000000000001','8bd50000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003',now()+interval '1 hour'),
 ('8bd60000-0000-4000-8000-000000000002','8bd50000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003',now()+interval '2 hours'),
 ('8bd60000-0000-4000-8000-000000000003','8bd50000-0000-4000-8000-000000000002','8bd10000-0000-4000-8000-000000000003',now()+interval '3 hours');
insert into auth.users(id,email,email_confirmed_at) values('8be90000-0000-4000-8000-000000000001','super-admin@example.invalid',now());
insert into public.profiles(id,display_name,account_type) values('8be90000-0000-4000-8000-000000000001','Super Admin','customer');
insert into private.platform_super_admins(user_id) values('8be90000-0000-4000-8000-000000000001');
update auth.users set email_confirmed_at=now() where id='8be90000-0000-4000-8000-000000000001';
insert into auth.mfa_factors(id,user_id,factor_type,status,created_at,updated_at) values('8be90000-0000-4000-8000-00000000aa01','8be90000-0000-4000-8000-000000000001','totp','verified',now(),now());
insert into auth.sessions(id,user_id,aal,factor_id,created_at,updated_at) values('8be90000-0000-4000-8000-00000000aa02','8be90000-0000-4000-8000-000000000001','aal2','8be90000-0000-4000-8000-00000000aa01',now(),now());
select set_config('request.jwt.claims','{"aal":"aal2","session_id":"8be90000-0000-4000-8000-00000000aa02"}',true);
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ begin
 if public.is_platform_super_admin() then raise exception 'owner has platform access';end if;
 begin perform public.platform_dashboard();raise exception 'owner dashboard';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
 begin perform public.platform_review(auth.uid(),'review','bad');raise exception 'owner review';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
 if has_table_privilege('authenticated','private.platform_super_admins','insert') then raise exception 'self privilege';end if;
end $$;
select set_config('test.cashier_code',public.ops_cashier_invite('8bd40000-0000-4000-8000-000000000001','cashier@example.invalid')::text,true);
select set_config('test.pair_code',public.ops_device_create('8bd40000-0000-4000-8000-000000000001','Front tablet')::text,true);
select set_config('request.jwt.claim.sub','8be90000-0000-4000-8000-000000000001',true);
do $$ declare d jsonb;k text; pl uuid;c uuid; begin
 if not public.is_platform_super_admin() or not public.is_platform_ad_admin() then raise exception 'admin missing';end if;
 d:=public.platform_dashboard();if (d->>'accounts')::int<7 or (d->'shop_receipts'->0->>'paid')::numeric<800 then raise exception 'dashboard';end if;
 foreach k in array array['users','organizations','shops','branches','stores','products','plans','markets','campaigns','banners','audit'] loop perform public.platform_list(k,'',0);end loop;
 pl:=public.platform_plan_save(null,'Plan A','TRY',600,100,true);
 perform public.platform_plan_save(pl,'Plan B','TRY',700,120,true);
 perform public.platform_trial_save('8bd20000-0000-4000-8000-000000000001',pl,30,false);
 perform public.platform_market_save('Türkiye','Istanbul','pilot');perform public.platform_market_save('Türkiye','Istanbul','live');
 perform public.platform_review('8bd10000-0000-4000-8000-000000000002','review','check');
 perform public.platform_hold('shop','8bd30000-0000-4000-8000-000000000001',true);
 perform public.banner_policy_save('cashier','direct',25,'TRY');perform public.banner_policy_save('tablet','direct',30,'TRY');
 c:=public.banner_request('Test advertiser','Cashier test','Demo',null,null,'cashier',1,25,'TRY');perform public.banner_activate_trial(c);
 c:=public.banner_request('Test advertiser','Tablet test','Demo',null,null,'tablet',1,30,'TRY');perform public.banner_activate_trial(c);
 if jsonb_array_length(public.platform_list('audit','',0))<8 then raise exception 'audit';end if;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ begin
 if public.platform_org_billing()->0->>'plan'<>'Plan B' then raise exception 'trial missing';end if;
 begin perform public.salon_publish('8bd30000-0000-4000-8000-000000000001','Test',true);raise exception 'hold bypassed';exception when others then if sqlerrm<>'platform_content_held' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','8be90000-0000-4000-8000-000000000001',true);
select public.platform_hold('shop','8bd30000-0000-4000-8000-000000000001',false);
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000005',true);
do $$ begin
 if public.banner_pick('8be90000-0000-4000-8000-000000000002')->>'source'<>'empty' then raise exception 'unlinked cashier';end if;
 perform public.ops_cashier_join(current_setting('test.cashier_code')::uuid);
 if public.banner_pick('8be90000-0000-4000-8000-000000000002')->'creative'->>'title'<>'Cashier test' then raise exception 'cashier audience';end if;
 begin perform public.platform_list('users');raise exception 'cashier list';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
end $$;
reset role;
set local role anon;
select set_config('request.jwt.claim.sub','',true);
select set_config('test.key',public.ops_device_pair(current_setting('test.pair_code')::uuid)::text,true);
do $$ declare key uuid:=current_setting('test.key')::uuid; c uuid;d jsonb;begin
 if public.ops_device_banner_pick('8be90000-0000-4000-8000-000000000002')->>'source'<>'empty' then raise exception 'invalid key';end if;
 d:=public.ops_device_banner_pick(key);if d->'creative'->>'title'<>'Tablet test' then raise exception 'tablet audience %',d;end if;
 c:=(d->'creative'->>'id')::uuid;perform public.ops_device_banner_event(key,c,false);perform public.ops_device_banner_event(key,c,false);perform public.ops_device_banner_event(key,c,true);
 if has_function_privilege('anon','public.platform_dashboard()','execute') then raise exception 'anon admin';end if;
end $$;
reset role;
update private.branch_display_devices set revoked_at=now() where access_hash=private.ops_hash(current_setting('test.key')::uuid);
set local role anon;
do $$ begin if public.ops_device_banner_pick(current_setting('test.key')::uuid)->>'source'<>'empty' then raise exception 'revoked device';end if;end $$;
reset role;
select 'PASS platform access, administration, billing, moderation, audit, cashier and tablet targeting' result;
