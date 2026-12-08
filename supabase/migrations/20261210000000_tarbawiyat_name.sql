-- anas (2026-12-08): مقالات are now called «تربويات». Only the notification title changes:
-- «تربوية جديدة: …» instead of «مقال جديد: …». Tables and kinds keep their names.

-- Publish -------------------------------------------------------------------------------------

-- Publishes article [p_id]. With [p_notify], parents who were not told about it yet get one
-- notification. Returns how many parents were notified now.
create or replace function public.publish_article(p_id uuid, p_notify boolean default true)
returns int
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  a articles;
  people_ids uuid[] := '{}';
  n int := 0;
  url text;
begin
  if not has_role('advisor') then
    raise exception 'only a general supervisor can publish articles' using errcode = '42501';
  end if;
  update articles set status = 'published' where id = p_id returning * into a;
  if a.id is null then
    raise exception 'article not found' using errcode = 'P0002';
  end if;
  if not p_notify or a.notified_at is not null then return 0; end if;

  select coalesce(array_agg(distinct r.person_id), '{}') into people_ids
  from person_roles r
  where r.role = 'parent' and r.person_id is distinct from auth.uid();
  n := cardinality(people_ids);

  update articles set notified_at = now(), recipients = n where id = p_id;
  perform queue_notification(people_ids, 'article', 'تربوية جديدة: ' || a.title,
    left(a.excerpt, 300), jsonb_build_object('article_id', a.id));

  -- Each sender run sends 200: wake it once more for every further 200 (as for announcements).
  url := notification_sender_url();
  if n > 200 and url is not null and exists (select 1 from pg_extension where extname = 'pg_net') then
    for i in 1 .. (n - 1) / 200 loop
      execute $q$select net.http_post(url := $1, body := '{}'::jsonb,
        headers := '{"Content-Type": "application/json"}'::jsonb)$q$ using url;
    end loop;
  end if;
  return n;
end $function$;
revoke execute on function public.publish_article(uuid, boolean) from public, anon;
grant execute on function public.publish_article(uuid, boolean) to authenticated;
