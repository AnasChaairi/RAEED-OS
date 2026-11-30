-- Checks who writes and reads «معلوماتي» (instructor_profiles). Run on a throwaway
-- Postgres 16 after local_stubs.sql and every migration in order. Never on the live database.
\set ON_ERROR_STOP 1
-- I1 teaches G1 (supervisor S1), I2 teaches G2 (supervisor S2), advisor A, parent P.
insert into auth.users(id) values
 ('00000000-0000-0000-0000-000000000001'),('00000000-0000-0000-0000-000000000002'),
 ('00000000-0000-0000-0000-000000000003'),('00000000-0000-0000-0000-000000000004'),
 ('00000000-0000-0000-0000-000000000005'),('00000000-0000-0000-0000-000000000006');
insert into people(id, full_name, phone) values
 ('00000000-0000-0000-0000-000000000001','Instructor 1','+212600000001'),
 ('00000000-0000-0000-0000-000000000002','Instructor 2','+212600000002'),
 ('00000000-0000-0000-0000-000000000003','Supervisor 1','+212600000003'),
 ('00000000-0000-0000-0000-000000000004','Supervisor 2','+212600000004'),
 ('00000000-0000-0000-0000-000000000005','Advisor','+212600000005'),
 ('00000000-0000-0000-0000-000000000006','Parent','+212600000006');
insert into person_roles values ('00000000-0000-0000-0000-000000000001','instructor'),('00000000-0000-0000-0000-000000000002','instructor'),
 ('00000000-0000-0000-0000-000000000003','instructor'),('00000000-0000-0000-0000-000000000004','instructor'),
 ('00000000-0000-0000-0000-000000000005','advisor'),('00000000-0000-0000-0000-000000000006','parent');
insert into groups(id, name, logo_letter) values ('10000000-0000-0000-0000-000000000001','G1','ا'),('10000000-0000-0000-0000-000000000002','G2','ب');
insert into group_instructors values ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000001'),
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000002');
insert into group_supervisors(group_id, person_id) values ('10000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000003'),
 ('10000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000004');
set role authenticated;

\echo '--- I1 saves their info (expect ok), then edits it'
set test.uid = '00000000-0000-0000-0000-000000000001';
insert into instructor_profiles(person_id, joined_year, work_field, interests) values
 ('00000000-0000-0000-0000-000000000001', 2021, 'طالب طب', 'القراءة');
update instructor_profiles set training_needs = 'التنشيط' where person_id = '00000000-0000-0000-0000-000000000001';
select count(*) = 1 as own_row from instructor_profiles where training_needs = 'التنشيط';

\echo '--- I1 writes for I2 (expect refused)'
do $$ begin
  insert into instructor_profiles(person_id, joined_year) values ('00000000-0000-0000-0000-000000000002', 2020);
  raise exception 'I1 wrote I2''s row';
exception when insufficient_privilege then null; end $$;

set test.uid = '00000000-0000-0000-0000-000000000002';
insert into instructor_profiles(person_id, council) values ('00000000-0000-0000-0000-000000000002', 'مجلس');
\echo '--- I2 sees only their own row (expect 1)'
select count(*) as i2_sees from instructor_profiles;

\echo '--- S1 sees I1 only (expect 1, I1)'
set test.uid = '00000000-0000-0000-0000-000000000003';
select person_id from instructor_profiles;
\echo '--- S1 cannot edit I1 (expect 0 rows updated)'
with u as (update instructor_profiles set interests = 'x' returning 1) select count(*) as s1_updated from u;

\echo '--- advisor sees both (expect 2)'
set test.uid = '00000000-0000-0000-0000-000000000005';
select count(*) as advisor_sees from instructor_profiles;

\echo '--- parent sees none and cannot insert (expect 0, refused)'
set test.uid = '00000000-0000-0000-0000-000000000006';
select count(*) as parent_sees from instructor_profiles;
do $$ begin
  insert into instructor_profiles(person_id) values ('00000000-0000-0000-0000-000000000006');
  raise exception 'parent wrote a row';
exception when insufficient_privilege then null; end $$;
\echo 'instructor_profiles_test: done'
