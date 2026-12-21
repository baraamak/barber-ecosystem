-- Run after platform-admin.sql + security-payments.sql in rollback transaction.
select set_config('test.individual',(select planned_entity::text from private.revenue_preferences where singleton),true);
select set_config('test.individual_web',(select id::text from private.revenue_accounts where entity_id=current_setting('test.individual')::uuid and channel='web_gateway'),true);
select set_config('test.individual_admob',(select id::text from private.revenue_accounts where entity_id=current_setting('test.individual')::uuid and channel='admob'),true);
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$begin
 begin perform public.revenue_manage('settings');raise exception 'non-admin read revenue';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
 if has_function_privilege('authenticated','public.revenue_connect(uuid,text,text)','execute') or has_function_privilege('authenticated','public.revenue_report_line(uuid,text,text,text,date,date,numeric,numeric,numeric,numeric)','execute') then raise exception 'client can fabricate revenue';end if;
end $$;
select set_config('request.jwt.claim.sub','8be90000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"aal":"aal1","session_id":"8be90000-0000-4000-8000-00000000aa02"}',true);
do $$begin
 begin perform public.revenue_manage('settings');raise exception 'MFA bypass';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
end $$;
select set_config('request.jwt.claims','{"aal":"aal2","session_id":"8be90000-0000-4000-8000-00000000aa02"}',true);
do $$declare d jsonb;begin
 d:=public.revenue_manage('settings');
 if jsonb_array_length(d->'entities')<>1 or jsonb_array_length(d->'accounts')<>6 then raise exception 'individual setup missing';end if;
 begin perform public.revenue_manage('save_entity',jsonb_build_object('id',current_setting('test.individual'),'kind','individual','legal_name','Changed','country','TR','reporting_currency','TRY'));raise exception 'historic identity edited';exception when others then if sqlerrm<>'profile_locked' then raise;end if;end;
 begin perform public.revenue_manage('setup_state',jsonb_build_object('id',current_setting('test.individual_web'),'state','not_started'));raise exception 'connected setup edited';exception when others then if sqlerrm<>'channel_locked' then raise;end if;end;
 perform public.revenue_manage('setup_state',jsonb_build_object('id',current_setting('test.individual_admob'),'state','ready_for_review'));
end $$;
select set_config('test.company',(public.revenue_manage('save_entity','{"kind":"company","legal_name":"Fixture Future Company","country":"TR","reporting_currency":"TRY"}')->>'id'),true);
select public.revenue_manage('select_entity',jsonb_build_object('id',current_setting('test.company')));
reset role;
select set_config('test.company_admob',(select id::text from private.revenue_accounts where entity_id=current_setting('test.company')::uuid and channel='admob'),true);
select set_config('test.company_web',(select id::text from private.revenue_accounts where entity_id=current_setting('test.company')::uuid and channel='web_gateway'),true);
do $$begin
 if (select planned_entity from private.revenue_preferences where singleton)<>current_setting('test.company')::uuid then raise exception 'planned profile not selected';end if;
 if (select revenue_account_id from private.payment_orders where id=current_setting('test.banner_order')::uuid)<>current_setting('test.individual_web')::uuid then raise exception 'old order moved';end if;
 if (select entity_id from private.revenue_accounts where channel='web_gateway' and connected_at is not null and retired_at is null)<>current_setting('test.individual')::uuid then raise exception 'planning cutover occurred';end if;
end $$;
set local role service_role;
select public.revenue_connect(current_setting('test.individual_admob')::uuid,'admob','fixture-individual-publisher-v1');
select set_config('test.report',public.revenue_report_line(current_setting('test.individual_admob')::uuid,'dec-1','ad_network','TRY',current_date-2,current_date-1,1000,30,100,20)::text,true);
do $$begin
 if public.revenue_report_line(current_setting('test.individual_admob')::uuid,'dec-1','ad_network','TRY',current_date-2,current_date-1,1000,30,100,20)::text<>current_setting('test.report') then raise exception 'duplicate report';end if;
 begin perform public.revenue_report_line(current_setting('test.individual_admob')::uuid,'dec-1','ad_network','TRY',current_date-2,current_date-1,1001,30,100,20);raise exception 'changed replay allowed';exception when others then if sqlerrm<>'statement_reference_conflict' then raise;end if;end;
 begin perform public.revenue_report_line(current_setting('test.company_admob')::uuid,'not-linked','ad_network','USD',current_date-2,current_date-1,100,0,0,0);raise exception 'unverified report accepted';exception when others then if sqlerrm<>'unverified_revenue_channel' then raise;end if;end;
end $$;
reset role;
update private.revenue_accounts set setup_state='ready_for_review' where id in (current_setting('test.company_admob')::uuid,current_setting('test.company_web')::uuid);
set local role service_role;
do $$begin
 begin perform public.revenue_connect(current_setting('test.company_web')::uuid,'fixture','future-merchant');raise exception 'active gateway cutover';exception when others then if sqlerrm<>'pause_gateway_and_reconcile' then raise;end if;end;
end $$;
select public.revenue_connect(current_setting('test.company_admob')::uuid,'admob','fixture-company-publisher-v2');
select public.revenue_report_line(current_setting('test.company_admob')::uuid,'dec-2','ad_network','USD',current_date-2,current_date-1,50,5,0,0);
-- Late old-account statements remain attributable to the individual.
select public.revenue_report_line(current_setting('test.individual_admob')::uuid,'late-correction','ad_network','TRY',current_date-2,current_date-1,0,0,0,10);
reset role;
update private.payment_configuration set enabled=false where singleton;
set local role service_role;
select public.revenue_connect(current_setting('test.company_web')::uuid,'fixture','future-merchant');
reset role;
do $$begin
 if (select net from private.revenue_statement_lines where id=current_setting('test.report')::uuid)<>850 then raise exception 'wrong reported net';end if;
 if (select count(*) from private.revenue_accounts where channel='admob' and connected_at is not null and retired_at is null)<>1 then raise exception 'two active channel accounts';end if;
 if (select revenue_account_id from private.payment_orders where id=current_setting('test.banner_order')::uuid)<>current_setting('test.individual_web')::uuid then raise exception 'old revenue reattributed';end if;
 if (select enabled from private.payment_configuration where singleton) then raise exception 'gateway enabled by migration';end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','8be90000-0000-4000-8000-000000000001',true);
do $$declare d jsonb;begin
 d:=public.revenue_manage('settings');
 if not exists(select from jsonb_array_elements(d->'totals') x where x->>'entity_id'=current_setting('test.individual') and x->>'currency'='TRY' and (x->>'net')::numeric=840) then raise exception 'individual totals missing';end if;
 if not exists(select from jsonb_array_elements(d->'totals') x where x->>'entity_id'=current_setting('test.company') and x->>'currency'='USD' and (x->>'net')::numeric=45) then raise exception 'company totals missing';end if;
 if d::text like '%fixture-individual-publisher%' or d::text like '%future-merchant%' then raise exception 'external account reference exposed';end if;
end $$;
reset role;
select 'PASS individual planning, six channels, MFA, immutable beneficiary, verified reporting, duplicate/refund math, multi-currency, company transition, historical orders and disabled gateway' result;
