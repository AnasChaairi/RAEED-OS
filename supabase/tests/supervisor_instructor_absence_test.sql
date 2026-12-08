-- Checks the مشرف الفئة recording an instructor's absence (optional reason) and who is notified. Run on a
-- throwaway Postgres 16 after local_stubs.sql and every migration in order. Never on the live database.
\set ON_ERROR_STOP 1
-- Parents A (kid1), B (kid2), instructor I and supervisor S of G1, instructor J of G2, advisor G.
insert into auth.users(id) values
 ('00000000-0000-0000-0000-00000000000a'),('00000000-0000-0000-0000-00000000000b'),
 ('00000000-0000-0000-0000-000000000001'),('00000000-0000-0000-0000-000000000002'),
 ('00000000-0000-0000-0000-000000000005'),('00000000-0000-0000-0000-000000000009');
insert into people(id, full_name, phone) values
 ('00000000-0000-0000-0000-00000000000a','Parent A','+212600000001'),
 ('00000000-0000-0000-0000-00000000000b','Parent B','+212600000002'),
 ('00000000-0000-0000-0000-000000000001','Instructor I','+212600000011'),
 ('00000000-0000-0000-0000-000000000002','Instructor J','+212600000012'),
 ('00000000-0000-0000-0000-000000000005','Supervisor S','+212600000005'),
 ('00000000-0000-0000-0000-000000000009','General G','+212600000009');
insert into person_roles values ('00000000-0000-0000-0000-00000000000a','parent'),('00000000-0000-0000-0000-00000000000b','parent'),
 ('00000000-0000-0000-0000-000000000001','instructor'),('00000000-0000-0000-0000-000000000002','instructor'),
 ('00000000-0000-0000-0000-000000000005','instructor'),('00000000-0000-0000-0000-000000000009','advisor');
insert into groups(id, name, logo_letter) values ('10000000-0000-0000-0000-000000000001','G1','ا'),('10000000-0000-0000-0000-000000000002','G2','ب');
insert into group_instructors(group_id, person_id) values ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001'),
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000002');
insert into group_supervisors(group_id, person_id) values ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000005');
insert into children(id, full_name) values ('20000000-0000-0000-0000-000000000001','آدم بنعلي'),('20000000-0000-0000-0000-000000000002','Kid Two');
insert into child_groups(child_id, group_id) values ('20000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001'),
 ('20000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001');
insert into child_parents(child_id, parent_id) values ('20000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-00000000000a'),
 ('20000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-00000000000b');
-- Sessions: s1 G1 tomorrow, s2 G1 yesterday, s3 G2 tomorrow, s4 G1 tomorrow cancelled.
insert into sessions(id, group_id, title, session_date, start_time, end_time, floor, status) values
 ('40000000-0000-0000-0000-000000000001','10000000-0000-0000-0000-000000000001','حفظ', current_date + 1, '10:00', '11:00', 1, 'planned'),
 ('40000000-0000-0000-0000-000000000002','10000000-0000-0000-0000-000000000001','حفظ', current_date - 1, '10:00', '11:00', 1, 'planned'),
 ('40000000-0000-0000-0000-000000000003','10000000-0000-0000-0000-000000000002','حفظ', current_date + 1, '10:00', '11:00', 1, 'planned'),
 ('40000000-0000-0000-0000-000000000004','10000000-0000-0000-0000-000000000001','حفظ', current_date + 1, '12:00', '13:00', 1, 'cancelled');
delete from notification_outbox;
-- s5: G1 tomorrow with instructor J picked (J does not teach G1).
insert into sessions(id, group_id, title, session_date, start_time, end_time, floor, status) values
 ('40000000-0000-0000-0000-000000000005','10000000-0000-0000-0000-000000000001','رحلة', current_date + 1, '15:00', '16:00', 1, 'planned');
insert into session_instructors(session_id, person_id) values ('40000000-0000-0000-0000-000000000005','00000000-0000-0000-0000-000000000002');

create or replace function pg_temp.must_fail(q text) returns text language plpgsql as $$
begin execute q; return 'ALLOWED (wrong)'; exception when others then return 'refused'; end $$;

set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000005';
insert into instructor_absences(session_id, person_id, reported_by)
  values ('40000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000005');
\echo '--- S recorded I absent from past s2 without reason: OK'
insert into instructor_absences(session_id, person_id, reported_by, reason)
  values ('40000000-0000-0000-0000-000000000005','00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000005','مرض');
\echo '--- S recorded picked J absent from s5 with reason: OK'
select 'S: I on s5 (not picked)', pg_temp.must_fail($q$insert into instructor_absences(session_id, person_id, reported_by)
  values ('40000000-0000-0000-0000-000000000005','00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000005')$q$);
select 'S: J on s3 (other group)', pg_temp.must_fail($q$insert into instructor_absences(session_id, person_id, reported_by)
  values ('40000000-0000-0000-0000-000000000003','00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000005')$q$);
select 'S: I on cancelled s4', pg_temp.must_fail($q$insert into instructor_absences(session_id, person_id, reported_by)
  values ('40000000-0000-0000-0000-000000000004','00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000005')$q$);
select 'S: blank reason', pg_temp.must_fail($q$insert into instructor_absences(session_id, person_id, reported_by, reason)
  values ('40000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000005','  ')$q$);
set test.uid = '00000000-0000-0000-0000-000000000001';
select 'I: no reason', pg_temp.must_fail($q$insert into instructor_absences(session_id, person_id) values ('40000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001')$q$);
select 'I: posing as supervisor for J', pg_temp.must_fail($q$insert into instructor_absences(session_id, person_id, reported_by)
  values ('40000000-0000-0000-0000-000000000005','00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000001')$q$);
insert into instructor_absences(session_id, person_id, reason) values ('40000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001','موعد');
\echo '--- I reported own absence on s1 (old app, no reported_by): OK'
reset role;
select 'rows', count(*), count(*) filter (where reported_by = '00000000-0000-0000-0000-000000000001') as self from instructor_absences;
\echo '--- notified'
select p.full_name, n.kind, n.title, n.body from notification_outbox n join people p on p.id = n.recipient_id order by n.id, 1;
delete from notification_outbox;

set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000002';
delete from instructor_absences where session_id = '40000000-0000-0000-0000-000000000005';
reset role;
select 'J cannot remove S''s record (expect 3)', count(*) from instructor_absences;
set role authenticated;
set test.uid = '00000000-0000-0000-0000-000000000005';
delete from instructor_absences where person_id = '00000000-0000-0000-0000-000000000001' and session_id = '40000000-0000-0000-0000-000000000001';
reset role;
select 'S cannot remove I''s own notice (expect 3)', count(*) from instructor_absences;
set role authenticated;
delete from instructor_absences where session_id = '40000000-0000-0000-0000-000000000002';
reset role;
select 'S removed own record (expect 2)', count(*) from instructor_absences;
select p.full_name, n.kind, n.title, n.body from notification_outbox n join people p on p.id = n.recipient_id order by 1;
