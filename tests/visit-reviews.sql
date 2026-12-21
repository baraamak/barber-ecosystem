-- Run after tests/walkin.sql inside the same rollback-only transaction.
select set_config('test.review_photo','data:image/jpeg;base64,/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDACAWGBwYFCAcGhwkIiAmMFA0MCwsMGJGSjpQdGZ6eHJmcG6AkLicgIiuim5woNqirr7EztDOfJri8uDI8LjKzsb/2wBDASIkJDAqMF40NF7GhHCExsbGxsbGxsbGxsbGxsbGxsbGxsbGxsbGxsbGxsbGxsbGxsbGxsbGxsbGxsbGxsbGxsb/wAARCAAQABADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUFBAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVWV1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAECAxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVmZ2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq8vP09fb3+Pn6/9oADAMBAAIRAxEAPwB9FFFYln//2Q==',true);
set local role authenticated;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$begin
 perform public.visit_review('photo_save',jsonb_build_object('id','8bd30000-0000-4000-8000-000000000001','photo',current_setting('test.review_photo')));
 begin perform public.visit_review('photo_save',jsonb_build_object('id','8bd30000-0000-4000-8000-000000000002','photo',current_setting('test.review_photo')));raise exception 'foreign photo edit';exception when others then if sqlerrm<>'not_authorized' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000003',true);
do $$begin
 perform public.visit_review('photo_save',jsonb_build_object('id','8bd10000-0000-4000-8000-000000000003','photo',current_setting('test.review_photo')));
 begin perform public.visit_review('photo_save',jsonb_build_object('id','8bd10000-0000-4000-8000-000000000003','photo','https://example.invalid/tracker'));raise exception 'remote tracker allowed';exception when others then if sqlerrm<>'invalid_photo' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000009',true);
do $$begin
 if public.visit_review('pending')<>'null'::jsonb or public.visit_review('detail',jsonb_build_object('appointment',current_setting('test.walkin'))) IS DISTINCT FROM 'null'::jsonb then raise exception 'foreign detail visible';end if;
 begin perform public.visit_review('submit',jsonb_build_object('appointment',current_setting('test.walkin'),'salon_stars',1,'barber_stars',1));raise exception 'foreign rating allowed';exception when others then if sqlerrm<>'rating_unavailable' then raise;end if;end;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000002',true);
do $$declare d jsonb;begin
 d:=public.visit_review('detail',jsonb_build_object('appointment',current_setting('test.walkin')));
 if d->>'salon_photo'<>current_setting('test.review_photo') or d->>'barber_photo'<>current_setting('test.review_photo') then raise exception 'review photos missing';end if;
 if public.visit_review('pending')='null'::jsonb then raise exception 'missing auto prompt';end if;
 begin perform public.visit_review('submit',jsonb_build_object('appointment',current_setting('test.walkin'),'salon_stars',6,'barber_stars',4));raise exception 'invalid score allowed';exception when others then if sqlerrm<>'invalid_rating' then raise;end if;end;
 perform public.visit_review('submit',jsonb_build_object('appointment',current_setting('test.walkin'),'salon_stars',4,'barber_stars',5,'barber_comment','Excellent'));
 begin perform public.visit_review('submit',jsonb_build_object('appointment',current_setting('test.walkin'),'salon_stars',1,'barber_stars',1));raise exception 'duplicate review allowed';exception when others then if sqlerrm<>'rating_unavailable' then raise;end if;end;
 d:=public.visit_review('detail',jsonb_build_object('appointment',current_setting('test.walkin')));
 if d->>'salon_stars'<>'4' or d->>'barber_stars'<>'5' then raise exception 'separate ratings not saved';end if;
 if public.visit_review('pending')->>'appointment_id'<>current_setting('test.walkin2') then raise exception 'wrong pending review';end if;
 perform public.visit_review('dismiss',jsonb_build_object('appointment',current_setting('test.walkin2')));
 if public.visit_review('pending')<>'null'::jsonb then raise exception 'dismissal ignored';end if;
 if jsonb_array_length(public.visit_review('list'))<>2 then raise exception 'dismissed visit not in history';end if;
 perform public.visit_review('submit',jsonb_build_object('appointment',current_setting('test.walkin2'),'salon_stars',3));
 perform public.visit_review('submit',jsonb_build_object('appointment',current_setting('test.walkin2'),'barber_stars',4));
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000003',true);
do $$begin
 if public.barber_rating('barber_list')->'summary'->>'average'<>'4.5' then raise exception 'existing barber reviews not updated';end if;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000001',true);
do $$begin
 if public.visit_review('photo_settings')->0->>'average'<>'3.5' then raise exception 'salon summary incorrect';end if;
end $$;
select set_config('request.jwt.claim.sub','8bd10000-0000-4000-8000-000000000004',true);
do $$begin
 if public.visit_review('photo_settings')::text like '%3.5%' then raise exception 'foreign salon rating leaked';end if;
end $$;
reset role;
do $$begin
 if has_table_privilege('authenticated','private.salon_ratings','insert') or has_function_privilege('anon','public.visit_review(text,jsonb)','execute') then raise exception 'unrestricted rating access';end if;
end $$;
select 'PASS separate verified reviews, customer isolation, both photos, dismiss/history, independent review, duplicate/invalid rejection, owner summaries and barber regression' result;
