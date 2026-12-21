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

update public.shops set public_listing=true where id in ('8bd30000-0000-4000-8000-000000000001','8bd30000-0000-4000-8000-000000000002');
insert into public.customers(id,branch_id,user_id,display_name,phone) values
 ('8bd70000-0000-4000-8000-000000000001','8bd40000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000002','Private customer','555-secret'),
 ('8bd70000-0000-4000-8000-000000000002','8bd40000-0000-4000-8000-000000000002',null,'Other private customer','555-other');
insert into public.appointments(id,branch_id,customer_id,barber_user_id,service_id,starts_at,ends_at,status,price_at_booking,booking_currency,customer_booked,booked_user_id) values
 ('8bd80000-0000-4000-8000-000000000001','8bd40000-0000-4000-8000-000000000001','8bd70000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003','8bd50000-0000-4000-8000-000000000001',now()-interval '20 min',now()+interval '10 min','confirmed',1000,'TRY',true,'8bd10000-0000-4000-8000-000000000002'),
 ('8bd80000-0000-4000-8000-000000000002','8bd40000-0000-4000-8000-000000000002','8bd70000-0000-4000-8000-000000000002','8bd10000-0000-4000-8000-000000000003','8bd50000-0000-4000-8000-000000000002',now()+interval '2 hours',now()+interval '2 hours 30 min','confirmed',800,'TRY',false,null);
insert into private.checkout_receipts(appointment_id,shop_id,customer_user_id,currency,gross,discount,paid,qualifies,completed_at,completed_by) values
 ('8bd80000-0000-4000-8000-000000000001','8bd30000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000002','TRY',1000,200,800,true,now(),'8bd10000-0000-4000-8000-000000000003');
update public.appointments set status='completed' where id='8bd80000-0000-4000-8000-000000000001';
insert into public.offered_times(id,service_id,barber_id,starts_at) values
 ('8bd60000-0000-4000-8000-000000000001','8bd50000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003',now()+interval '1 hour'),
 ('8bd60000-0000-4000-8000-000000000002','8bd50000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000003',now()+interval '2 hours'),
 ('8bd60000-0000-4000-8000-000000000003','8bd50000-0000-4000-8000-000000000002','8bd10000-0000-4000-8000-000000000003',now()+interval '3 hours');

update auth.users set email_confirmed_at=now() where id in ('8bd10000-0000-4000-8000-000000000001','8bd10000-0000-4000-8000-000000000002','8bd10000-0000-4000-8000-000000000003','8bd10000-0000-4000-8000-000000000004');
insert into auth.users(id,email,email_confirmed_at) values('8be90000-0000-4000-8000-000000000001','hiring-admin@example.invalid',now());
insert into public.profiles(id,display_name,account_type) values('8be90000-0000-4000-8000-000000000001','Admin','customer');
insert into private.platform_super_admins(user_id) values('8be90000-0000-4000-8000-000000000001');
update auth.users set email_confirmed_at=now() where id='8be90000-0000-4000-8000-000000000001';
insert into auth.mfa_factors(id,user_id,factor_type,status,created_at,updated_at) values('8be90000-0000-4000-8000-00000000aa01','8be90000-0000-4000-8000-000000000001','totp','verified',now(),now());
insert into auth.sessions(id,user_id,aal,factor_id,created_at,updated_at) values('8be90000-0000-4000-8000-00000000aa02','8be90000-0000-4000-8000-000000000001','aal2','8be90000-0000-4000-8000-00000000aa01',now(),now());
select set_config('request.jwt.claims','{"aal":"aal2","session_id":"8be90000-0000-4000-8000-00000000aa02"}',true);
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
do $$ begin
 if jsonb_array_length(public.barber_rating('customer_list'))<>1 then raise exception 'rating list missing';end if;
 perform public.barber_rating('submit','{"appointment":"8bd80000-0000-4000-8000-000000000001","stars":5,"comment":"Good service"}');
 begin perform public.barber_rating('submit','{"appointment":"8bd80000-0000-4000-8000-000000000001","stars":1}');raise exception 'duplicate allowed';exception when others then if sqlerrm<>'rating_unavailable' then raise;end if;end;
 begin perform public.barber_rating('submit','{"appointment":"8bd80000-0000-4000-8000-000000000002","stars":5}');raise exception 'unpaid allowed';exception when others then if sqlerrm<>'rating_unavailable' then raise;end if;end;
 begin perform public.hiring('search');raise exception 'customer hiring access';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000003',true);
do $$ declare x jsonb;begin
 x:=public.barber_rating('barber_list');if x->'summary'->>'average'<>'5.0' or x::text like '%Private customer%' then raise exception 'rating incorrectly shown %',x;end if;
end $$;
select set_config('test.candidate',(public.hiring('save','{"title":"Experienced barber","description":"Test candidate","job_type":"full_time","experience":7,"locations":[{"country":"Türkiye","province":"Istanbul","city":"Fatih"},{"country":"Türkiye","province":"Ankara","city":"Çankaya"}]}')->>'id'),true);
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
select public.hiring('branch_location','{"branch":"8bd40000-0000-4000-8000-000000000001","location":{"country":"Türkiye","province":"Istanbul","city":"Fatih","district":"Aksaray"}}');
select set_config('test.vacancy',(public.hiring('save','{"branch":"8bd40000-0000-4000-8000-000000000001","title":"Hiring barber","description":"Full time job","job_type":"full_time","experience":2}')->>'id'),true);
do $$ declare x jsonb;begin
 x:=public.hiring('search','{"country":"Türkiye","province":"Istanbul","city":"Fatih","district":"Aksaray"}');if x->0->>'title'<>'Experienced barber' or x->0->>'sponsored'<>'false' then raise exception 'organic initial %',x;end if;
 if jsonb_array_length(public.hiring('search','{"country":"Türkiye","province":"Izmir"}'))<>0 then raise exception 'location filter';end if;
 begin perform public.hiring('admin_policy','{"daily_rate":50,"currency":"TRY"}');raise exception 'owner sets rate';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
 begin perform public.hiring('branch_location','{"branch":"8bd40000-0000-4000-8000-000000000002","location":{"country":"Türkiye","province":"Istanbul","city":"Fatih"}}');raise exception 'cross branch';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','8be90000-0000-4000-8000-000000000001',true);
select public.hiring('admin_policy','{"daily_rate":50,"currency":"TRY"}');
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000003',true);
do $$ declare x jsonb;begin
 x:=public.hiring('search','{"country":"Türkiye","province":"Istanbul","city":"Fatih","district":"Aksaray"}');if x->0->>'title'<>'Hiring barber' then raise exception 'vacancy filter %',x;end if;
 if jsonb_array_length(public.hiring('search','{"district":"Other district"}'))<>0 then raise exception 'wrong neighborhood';end if;
 perform public.hiring('interest_send',jsonb_build_object('id',current_setting('test.vacancy'),'message','I would like an interview.'));
 begin perform public.hiring('ad_request',jsonb_build_object('id',current_setting('test.candidate'),'targets','[{"country":"Türkiye","province":"Istanbul"},{"country":"Türkiye","province":"Ankara","city":"Çankaya"}]'::jsonb,'days',7,'currency','TRY','expected_total',1));raise exception 'forged quote';exception when others then if sqlerrm<>'price_changed' then raise;end if;end;
end $$;
select set_config('test.ad',(public.hiring('ad_request',jsonb_build_object('id',current_setting('test.candidate'),'targets','[{"country":"Türkiye","province":"Istanbul"},{"country":"Türkiye","province":"Ankara","city":"Çankaya"}]'::jsonb,'days',7,'currency','TRY','expected_total',350))->>'id'),true);
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ declare x jsonb;begin
 x:=public.hiring('search','{"country":"Türkiye","province":"Istanbul","city":"Fatih"}');if x->0->>'sponsored'<>'false' then raise exception 'unpaid promoted';end if;
 x:=public.hiring('settings');if x->'interests'->0->>'message'<>'I would like an interview.' then raise exception 'inbox not received';end if;
 perform public.hiring('interest_reply',jsonb_build_object('id',x->'interests'->0->>'id','state','accepted','response','Let us arrange a visit.'));
 perform public.hiring('interest_send',jsonb_build_object('id',current_setting('test.candidate'),'branch','8bd40000-0000-4000-8000-000000000001','message','Job available.'));
end $$;
select set_config('request.jwt.claim.sub','8be90000-0000-4000-8000-000000000001',true);
select public.hiring('admin_activate',jsonb_build_object('id',current_setting('test.ad')));
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ declare x jsonb;begin
 x:=public.hiring('search','{"country":"Türkiye","province":"Istanbul","city":"Fatih"}');if x->0->>'sponsored'<>'true' then raise exception 'targeted ad missing %',x;end if;
 x:=public.hiring('search','{"country":"Türkiye","province":"Ankara","city":"Çankaya"}');if x->0->>'sponsored'<>'false' then raise exception 'advertiser seen outside actual branch';end if;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000004',true);
select public.hiring('branch_location','{"branch":"8bd40000-0000-4000-8000-000000000002","location":{"country":"Syria","province":"Damascus","city":"Damascus","district":"Other"}}');
do $$ declare x jsonb;begin
 x:=public.hiring('search','{"country":"Türkiye","province":"Istanbul"}');if x->0->>'sponsored'<>'false' then raise exception 'cross country ad';end if;
 if jsonb_array_length(public.hiring('settings')->'interests')<>0 then raise exception 'private inbox leaked';end if;
 if has_table_privilege('authenticated','private.hiring_posts','insert') then raise exception 'private grant';end if;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000003',true);
do $$ declare x jsonb;begin
 x:=public.hiring('settings');if jsonb_array_length(x->'interests')<>2 then raise exception 'candidate inbox';end if;
 perform public.hiring('close',jsonb_build_object('id',current_setting('test.candidate')));
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ begin if jsonb_array_length(public.hiring('search','{"country":"Türkiye","province":"Istanbul"}'))<>0 then raise exception 'closed candidate appeared';end if;end $$;

reset role;
insert into auth.users(id,email,email_confirmed_at) values('8bd10000-0000-4000-8000-000000000007','career-other-barber@example.invalid',now());
insert into public.profiles(id,display_name,account_type) values('8bd10000-0000-4000-8000-000000000007','Second barber','barber');
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000003',true);
select public.hiring('save',jsonb_build_object('id',current_setting('test.candidate'),'title','Experienced barber','job_type','full_time','experience',7,'active',true,'locations','[{"country":"Türkiye","province":"Istanbul","city":"Fatih"}]'::jsonb,'compensation','{"mode":"mixed","currency":"TRY","period":"month","min":20000,"max":30000,"commission":20}'::jsonb));
select public.career('profile_save','{"headline":"Hair specialist","skills":"Fade","languages":"Arabic, Turkish","work_history":"Three salons","certificates":"Self-reported training","shared":false}');
select public.career('photo_add',jsonb_build_object('image_data','data:image/jpeg;base64,/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAgGBgcGBQgHBwcJCQgKDBQNDAsLDBkSEw8UHRofHh0aHBwgJC4nICIsIxwcKDcpLDAxNDQ0Hyc5PTgyPC4zNDL/2wBDAQkJCQwLDBgNDRgyIRwhMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjIyMjL/wAARCAAUABQDASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwDMoooryjsCiiigAooooAKKKKAP/9k=','caption','Synthetic fixture'));
select public.career('alert_save','{"enabled":true,"locations":[{"country":"Türkiye","province":"Istanbul","city":"Fatih"}],"job_type":"full_time","experience":7,"search":"Hiring"}');
do $$ declare x jsonb;begin
 x:=public.career('alert_list');if jsonb_array_length(x->'matches')<>1 then raise exception 'matching vacancy missing %',x;end if;
 if jsonb_array_length(public.career('profile_get')->'photos')<>1 then raise exception 'photo missing';end if;
 begin perform public.career('photo_add','{"image_data":"data:image/jpeg;base64,YWJj"}');raise exception 'malformed photo allowed';exception when others then if sqlerrm<>'invalid_photo' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ declare x jsonb;begin
 x:=public.hiring('search','{"country":"Türkiye","province":"Istanbul"}');if x->0->'compensation'->>'commission'<>'20' then raise exception 'salary not returned %',x;end if;
 x:=public.career('candidate_detail',jsonb_build_object('post',current_setting('test.candidate')));if x->'profile'<>'null'::jsonb then raise exception 'private profile leaked';end if;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000003',true);
select public.career('profile_save','{"headline":"Hair specialist","skills":"Fade","languages":"Arabic, Turkish","work_history":"Three salons","certificates":"Self-reported training","shared":true}');
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ declare x jsonb;begin
 x:=public.career('candidate_detail',jsonb_build_object('post',current_setting('test.candidate')));if x->'profile'->>'headline'<>'Hair specialist' or jsonb_array_length(x->'photos')<>1 then raise exception 'shared profile missing %',x;end if;
end $$;
select public.hiring('save',jsonb_build_object('id',current_setting('test.vacancy'),'branch','8bd40000-0000-4000-8000-000000000001','title','Hiring barber','job_type','full_time','experience',2,'compensation','{"mode":"fixed","currency":"TRY","period":"month","min":25000,"max":30000}'::jsonb));
select set_config('test.course',(public.career('course_save',jsonb_build_object('branch','8bd40000-0000-4000-8000-000000000001','title','Fade class','description','Practice','starts_at',now()+interval '1 day','ends_at',now()+interval '1 day 2 hours','seats',1,'fee',500,'currency','TRY'))->>'id'),true);
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000004',true);
do $$ begin
 begin perform public.career('course_close',jsonb_build_object('id',current_setting('test.course')));raise exception 'cross owner closed';exception when others then if sqlerrm<>'not_found' then raise;end if;end;
 if jsonb_array_length(public.career('course_settings')->'courses')<>0 then raise exception 'other courses leaked';end if;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000003',true);
do $$ declare x jsonb;begin
 x:=public.career('course_search','{"country":"Türkiye","province":"Istanbul"}');if x->0->>'title'<>'Fade class' or x->0->>'available'<>'1' then raise exception 'course search %',x;end if;
 if jsonb_array_length(public.career('course_search','{"country":"Syria"}'))<>0 then raise exception 'course location mismatch';end if;
 perform public.career('course_apply',jsonb_build_object('id',current_setting('test.course'),'note','Interested'));
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000007',true);
select public.career('course_apply',jsonb_build_object('id',current_setting('test.course')));
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ declare x jsonb; a text; b text;begin
 x:=public.career('course_settings');select r->>'id' into a from jsonb_array_elements(x->'requests') r where r->>'barber'='Barber';select r->>'id' into b from jsonb_array_elements(x->'requests') r where r->>'barber'='Second barber';
 perform public.career('course_reply',jsonb_build_object('id',a,'state','accepted'));
 begin perform public.career('course_reply',jsonb_build_object('id',b,'state','accepted'));raise exception 'capacity exceeded';exception when others then if sqlerrm<>'course_full' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','8be90000-0000-4000-8000-000000000001',true);
select public.career('admin_profile_hold','{"id":"8bd10000-0000-4000-8000-000000000003","held":true}');
select public.career('admin_course_hold',jsonb_build_object('id',current_setting('test.course'),'held',true));
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$ begin
 if public.career('candidate_detail',jsonb_build_object('post',current_setting('test.candidate')))->'profile'<>'null'::jsonb then raise exception 'held portfolio exposed';end if;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000003',true);
do $$ begin
 if jsonb_array_length(public.career('course_search'))<>0 then raise exception 'held course exposed';end if;
 perform public.career('alert_save','{"enabled":false}');
 if jsonb_array_length(public.career('alert_list')->'matches')<>0 then raise exception 'disabled alert exposed';end if;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
do $$ begin
 begin perform public.career('profile_get');raise exception 'customer career access';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
 if has_table_privilege('authenticated','private.career_photos','select') then raise exception 'photo table access';end if;
end $$;
reset role;
select 'PASS: prior hiring regression, compensation, private and shared portfolio, photo validation, opt-in matching, course capacity and isolation, admin holds' result;
