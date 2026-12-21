-- Run AFTER platform-admin.sql in the SAME rollback transaction.
update auth.users set email_confirmed_at=now() where id in ('8bd10000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000004');
insert into public.organization_owners(organization_id,user_id,ownership_percent) values('8bd20000-0000-4000-8000-000000000002','8bd10000-0000-4000-8000-000000000004',100);
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ begin
 begin if exists(select 1 from public.organization_owners where organization_id='8bd20000-0000-4000-8000-000000000002') then raise exception 'foreign ownership leaked';end if; exception when insufficient_privilege then null;end;
 begin insert into public.organization_members(organization_id,user_id,role) values('8bd20000-0000-4000-8000-000000000002',auth.uid(),'owner');raise exception 'foreign membership allowed';exception when insufficient_privilege then null;end;
 begin update public.profiles set account_type='barber' where id=auth.uid();raise exception 'role switch allowed';exception when others then if sqlerrm<>'account_type_locked' and sqlstate<>'42501' then raise;end if;end;
 if has_function_privilege('authenticated','public.payment_settle(uuid,text,text,bigint,text)','execute') then raise exception 'settlement exposed';end if;
 begin perform public.payment_start('subscription','8bd20000-0000-4000-8000-000000000001');raise exception 'gateway enabled';exception when others then if sqlerrm<>'gateway_not_configured' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','8be90000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"aal":"aal1","session_id":"8be90000-0000-4000-8000-00000000aa02"}',true);
do $$ begin
 if not public.platform_admin_eligible() or public.is_platform_super_admin() or public.is_platform_ad_admin() then raise exception 'MFA bypass';end if;
 begin perform public.platform_dashboard();raise exception 'MFA dashboard bypass';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
end $$;
select set_config('request.jwt.claims','{"aal":"aal2","session_id":"8be90000-0000-4000-8000-00000000aa99"}',true);
do $$ begin if public.is_platform_super_admin() then raise exception 'revoked/nonexistent session bypass';end if;end $$;
select set_config('request.jwt.claims','{"aal":"aal2","session_id":"8be90000-0000-4000-8000-00000000aa02"}',true);
do $$ begin if not public.is_platform_super_admin() then raise exception 'valid MFA blocked';end if;end $$;
select public.banner_policy_save('guest','direct',50,'TRY');
select set_config('test.payment_plan',public.platform_plan_save(null,'Paid fixture plan','TRY',100,20,true)::text,true);
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
select set_config('test.payment_banner',public.banner_request('Payment fixture','Paid campaign','Test',null,null,'guest',7,350,'TRY')::text,true);
select set_config('request.jwt.claim.sub','8be90000-0000-4000-8000-000000000001',true);
select public.banner_payment_review(current_setting('test.payment_banner')::uuid,true);
reset role;
-- Only the rollback fixture enables a simulated provider.
update private.revenue_entities set legal_name='Fixture Individual' where id=(select planned_entity from private.revenue_preferences where singleton);
update private.revenue_accounts set setup_state='ready_for_review' where channel='web_gateway' and entity_id=(select planned_entity from private.revenue_preferences where singleton);
select private.revenue_connect((select id from private.revenue_accounts where channel='web_gateway' and entity_id=(select planned_entity from private.revenue_preferences where singleton)),'fixture','fixture-merchant');
update private.payment_configuration set provider='fixture',enabled=true where singleton;
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
select set_config('test.banner_order',(public.payment_start('banner',current_setting('test.payment_banner')::uuid)->>'id'),true);
select set_config('test.subscription_order',(public.payment_start('subscription','8bd20000-0000-4000-8000-000000000001',current_setting('test.payment_plan')::uuid)->>'id'),true);
do $$begin
 if (public.payment_start('banner',current_setting('test.payment_banner')::uuid)->>'id')<>current_setting('test.banner_order') then raise exception 'duplicate order';end if;
 if jsonb_array_length(public.payment_history()->'orders')<>2 then raise exception 'own history missing';end if;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000004',true);
do $$begin
 if jsonb_array_length(public.payment_history()->'orders')<>0 then raise exception 'foreign order leaked';end if;
 begin perform public.payment_start('banner',current_setting('test.payment_banner')::uuid);raise exception 'foreign campaign order';exception when others then if sqlerrm<>'not_available' then raise;end if;end;
end $$;
reset role;
set local role service_role;
do $$ declare id uuid:=current_setting('test.banner_order')::uuid; sub uuid:=current_setting('test.subscription_order')::uuid;begin
 begin perform public.payment_settle(id,'fixture','fixture-ref',1,'TRY');raise exception 'wrong amount accepted';exception when others then if sqlerrm<>'payment_mismatch' then raise;end if;end;
 if public.payment_settle(id,'fixture','fixture-ref',35000,'TRY')<>'paid' then raise exception 'payment not applied';end if;
 if public.payment_settle(id,'fixture','fixture-ref',35000,'TRY')<>'paid' then raise exception 'repeat not idempotent';end if;
 begin perform public.payment_settle(sub,'fixture','fixture-ref',10000,'TRY');raise exception 'reused reference accepted';exception when unique_violation then null;end;
 if public.payment_settle(sub,'fixture','fixture-sub',10000,'TRY')<>'paid' then raise exception 'subscription not applied';end if;
end $$;
reset role;
do $$begin
 if (select status from private.banner_campaigns where id=current_setting('test.payment_banner')::uuid)<>'active_paid' then raise exception 'paid ad not active';end if;
 if (select count(*) from private.payment_subscription_periods where order_id=current_setting('test.subscription_order')::uuid)<>1 then raise exception 'subscription not unique';end if;
end $$;
set local role anon;
select set_config('request.jwt.claim.sub','',true);
do $$begin if public.banner_pick(gen_random_uuid())->>'source'<>'direct_paid' then raise exception 'paid ad not visible';end if;end $$;
reset role;
set local role service_role;
select public.payment_refund(current_setting('test.banner_order')::uuid,'fixture','fixture-ref');
select public.payment_refund(current_setting('test.subscription_order')::uuid,'fixture','fixture-sub');
reset role;
do $$begin
 if (select status from private.banner_campaigns where id=current_setting('test.payment_banner')::uuid)<>'stopped' then raise exception 'refund not stopped';end if;
 if (select revoked_at from private.payment_subscription_periods where order_id=current_setting('test.subscription_order')::uuid) is null then raise exception 'refund not revoked';end if;
end $$;
select 'PASS MFA, live session, org isolation, role changes, disabled gateway, payment provenance isolation, price mismatch, idempotency, paid publication, subscription and refund' result;
