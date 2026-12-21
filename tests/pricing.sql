-- Requires platform-admin.sql fixtures; execute in a rolled-back transaction.
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$begin
 if public.pricing_catalog()->>'preview_visible'<>'false' then raise exception 'unexpected preview';end if;
 begin perform public.pricing_manage();raise exception 'owner admin access';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
 if has_table_privilege('authenticated','private.pricing_packages','update') then raise exception 'direct price edits';end if;
end $$;
select set_config('request.jwt.claim.sub','8be90000-0000-4000-8000-000000000001',true);
do $$declare d jsonb;p uuid;k uuid;
begin
 d:=public.pricing_manage();if jsonb_array_length(d->'packages')<>7 or d->>'gateway_enabled'<>'false' then raise exception 'bad defaults';end if;
 p:=public.platform_plan_save(null,'Catalog salon fixture','TRY',500,125,true);
 perform public.pricing_manage('plan_details',jsonb_build_object('id',p,'description','Fixture','trial_days',30,'visible',true));
 k:=(public.pricing_manage('save_package',jsonb_build_object('kind','barber_job','name','Catalog job fixture','currency','TRY','price',100,'duration_days',7,'trial_days',0,'visible',true,'offer_price',80,'offer_start',(now() at time zone 'UTC')::date-1,'offer_end',(now() at time zone 'UTC')::date+1))->>'id')::uuid;
 perform set_config('test.job_package',k::text,true);
 begin
 perform public.pricing_manage('save_package',jsonb_build_object('kind','barber_job','name','Unpriced','currency','TRY','duration_days',7,'trial_days',0,'visible',true));raise exception 'unpriced published';
 exception when check_violation then null;end;
 begin
 perform public.pricing_manage('save_package',jsonb_build_object('kind','barber_job','name','Bad offer','currency','TRY','price',100,'duration_days',7,'trial_days',0,'visible',true,'offer_price',110,'offer_start',current_date,'offer_end',current_date));raise exception 'bad discount';
 exception when check_violation then null;end;
 perform public.pricing_manage('set_preview','{"visible":true}');
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$declare d jsonb;begin
 d:=public.pricing_catalog();if jsonb_array_length(d->'plans')<>1 or d->'plans'->0->>'monthly_price'<>'500' then raise exception 'salon plan price';end if;
 if jsonb_array_length(d->'packages')<>0 then raise exception 'cross-role packages';end if;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000003',true);
do $$declare d jsonb;begin
 d:=public.pricing_catalog();if jsonb_array_length(d->'plans')<>0 or jsonb_array_length(d->'packages')<>1 or d->'packages'->0->>'offer_price'<>'80' then raise exception 'barber catalog';end if;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
do $$begin
 begin perform public.pricing_catalog();raise exception 'customer catalog';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','8be90000-0000-4000-8000-000000000001',true);
select public.pricing_manage('save_package',jsonb_build_object('id',current_setting('test.job_package'),'kind','barber_job','name','Catalog job fixture','currency','TRY','price',100,'duration_days',7,'trial_days',0,'visible',true,'offer_price',80,'offer_start',current_date-3,'offer_end',current_date-2));
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000003',true);
do $$begin if public.pricing_catalog()->'packages'->0->>'offer_price' is not null then raise exception 'expired offer';end if;end $$;
select set_config('request.jwt.claim.sub','8be90000-0000-4000-8000-000000000001',true);
select public.pricing_manage('set_preview','{"visible":false}');
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000003',true);
do $$begin if jsonb_array_length(public.pricing_catalog()->'packages')<>0 then raise exception 'preview hide failed';end if;end $$;
reset role;
do $$begin if (select enabled from private.payment_configuration where singleton) then raise exception 'gateway turned on';end if;end $$;
select 'PASS pricing drafts, authorized preview, real salon prices, offers, role isolation, expiry and no payment' result;
