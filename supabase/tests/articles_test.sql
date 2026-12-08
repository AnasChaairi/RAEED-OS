-- Checks who writes, reads and is notified about مقالات (20261209000000_articles.sql).
-- Run on a throwaway Postgres 16 after local_stubs.sql and every migration in order. Never
-- on the live database.
\set ON_ERROR_STOP 1
-- People: parents A and B, instructor I, advisor G (also a parent), advisor H.
insert into auth.users(id) values
 ('00000000-0000-0000-0000-00000000000a'),('00000000-0000-0000-0000-00000000000b'),
 ('00000000-0000-0000-0000-000000000007'),('00000000-0000-0000-0000-000000000009'),
 ('00000000-0000-0000-0000-000000000008');
insert into people(id, full_name, phone) values
 ('00000000-0000-0000-0000-00000000000a','A parent','+212600000001'),
 ('00000000-0000-0000-0000-00000000000b','B parent','+212600000002'),
 ('00000000-0000-0000-0000-000000000007','I instructor','+212600000007'),
 ('00000000-0000-0000-0000-000000000008','H advisor','+212600000008'),
 ('00000000-0000-0000-0000-000000000009','G advisor','+212600000009');
insert into person_roles values ('00000000-0000-0000-0000-00000000000a','parent'),
 ('00000000-0000-0000-0000-00000000000b','parent'),('00000000-0000-0000-0000-000000000007','instructor'),
 ('00000000-0000-0000-0000-000000000008','advisor'),('00000000-0000-0000-0000-000000000009','advisor'),
 ('00000000-0000-0000-0000-000000000009','parent');

create function got(t text) returns text language sql security definer as $$
  select coalesce(string_agg(split_part(p.full_name, ' ', 1), ',' order by p.full_name), '-')
  from notification_outbox o join people p on p.id = o.recipient_id
  where o.kind = 'article' and o.title = 'تربوية جديدة: ' || t
$$;
create function check_eq(label text, actual text, expected text) returns text language plpgsql as $$
begin
  if actual is distinct from expected then raise exception '% : got %, expected %', label, actual, expected; end if;
  return 'ok  ' || label || ' = ' || actual;
end $$;

set role authenticated;
\echo '=== the advisor writes drafts'
set test.uid = '00000000-0000-0000-0000-000000000009';
insert into articles(id, title, content, excerpt) values
 ('20000000-0000-0000-0000-000000000001', 'مقال أول', '[{"insert":"نص\n"}]', 'نص'),
 ('20000000-0000-0000-0000-000000000002', 'مسودة', '[{"insert":"x\n"}]', 'x');
select check_eq('author set', (select count(*) from articles where author_id = '00000000-0000-0000-0000-000000000009')::text, '2');
select check_eq('draft not published', (select published_at is null from articles where title = 'مسودة')::text, 'true');

\echo '=== parents do not see drafts'
set test.uid = '00000000-0000-0000-0000-00000000000a';
select check_eq('parent sees no drafts', (select count(*) from articles)::text, '0');
select check_eq('parent cannot read draft pictures', can_read_article_files('20000000-0000-0000-0000-000000000001')::text, 'false');

\echo '=== publish notifies the parents (not the author), once'
set test.uid = '00000000-0000-0000-0000-000000000009';
select check_eq('notified count', publish_article('20000000-0000-0000-0000-000000000001')::text, '2');
select check_eq('notified', got('مقال أول'), 'A,B');
select check_eq('publish again: nobody', publish_article('20000000-0000-0000-0000-000000000001')::text, '0');
select check_eq('still once', got('مقال أول'), 'A,B');
update articles set title = 'مقال أول', excerpt = 'معدل' where id = '20000000-0000-0000-0000-000000000001';
select check_eq('edit notifies nobody', got('مقال أول'), 'A,B');
select check_eq('quiet publish', publish_article('20000000-0000-0000-0000-000000000002', false)::text, '0');
select check_eq('quiet publish: nobody', got('مسودة'), '-');

\echo '=== who reads'
set test.uid = '00000000-0000-0000-0000-00000000000a';
select check_eq('parent reads published', (select count(*) from articles)::text, '2');
select check_eq('parent reads pictures', can_read_article_files('20000000-0000-0000-0000-000000000001')::text, 'true');
set test.uid = '00000000-0000-0000-0000-000000000007';
select check_eq('instructor reads none', (select count(*) from articles)::text, '0');
set test.uid = '00000000-0000-0000-0000-000000000008';
select check_eq('other advisor reads all', (select count(*) from articles)::text, '2');

\echo '=== only advisors write'
set test.uid = '00000000-0000-0000-0000-00000000000a';
do $$ begin
  insert into articles(title) values ('x');
  raise exception 'parent inserted';
exception when insufficient_privilege then raise notice 'ok  parent cannot insert';
end $$;
update articles set title = 'hacked';
select check_eq('parent update changes nothing', (select count(*) from articles where title = 'hacked')::text, '0');
delete from articles;
select check_eq('parent delete changes nothing', (select count(*) from articles)::text, '2');
do $$ begin
  perform publish_article('20000000-0000-0000-0000-000000000001');
  raise exception 'parent published';
exception when insufficient_privilege then raise notice 'ok  parent cannot publish';
end $$;
do $$ begin
  perform delete_article('20000000-0000-0000-0000-000000000001');
  raise exception 'parent deleted';
exception when insufficient_privilege then raise notice 'ok  parent cannot delete';
end $$;

\echo '=== delete takes it out of the bells'
set test.uid = '00000000-0000-0000-0000-000000000008';
select delete_article('20000000-0000-0000-0000-000000000001');
select check_eq('gone from bells', got('مقال أول'), '-');
select check_eq('gone from table', (select count(*) from articles)::text, '1');
\echo 'all article checks passed'
