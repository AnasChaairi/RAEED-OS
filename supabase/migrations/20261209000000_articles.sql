-- Request from anas (2026-12-07): the مشرف العام writes مقالات (blog-style articles with
-- headings, styling and pictures) and أولياء الأمور read them in their «مقالات» section.
-- An article starts as a draft; publishing it sends parents one notification (optional).
-- Later edits notify nobody.

-- Kinds ---------------------------------------------------------------------------------------

alter table public.notification_outbox drop constraint if exists notification_outbox_kind_check;
alter table public.notification_outbox add constraint notification_outbox_kind_check check (kind in (
  'session_created', 'session_changed', 'session_cancelled', 'absence_alert',
  'child_message', 'child_message_reply', 'child_message_like', 'instructor_absence',
  'session_reminder', 'activity_created', 'activity_changed', 'activity_cancelled', 'activity_reminder',
  'child_absence', 'homework_assigned',
  'session_assigned', 'session_unassigned', 'session_observation', 'child_note', 'child_absent',
  'child_absence_cancelled', 'instructor_absence_cancelled',
  'homework_changed', 'homework_cancelled', 'homework_reminder',
  'announcement', 'article'));

-- Table ---------------------------------------------------------------------------------------

-- content: the text as a Quill Delta (a JSON list of insert operations with their styles).
-- Pictures inside it, and cover_path, name files in the private bucket "article-images",
-- under "<article id>/". excerpt: the first lines as plain text, for cards and the push.
create table if not exists public.articles (
  id uuid primary key default gen_random_uuid(),
  title text not null check (length(btrim(title)) between 1 and 200),
  cover_path text,
  content jsonb not null default '[{"insert": "\n"}]'::jsonb check (jsonb_typeof(content) = 'array'),
  excerpt text not null default '' check (length(excerpt) <= 400),
  status text not null default 'draft' check (status in ('draft', 'published')),
  author_id uuid references public.people (id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  published_at timestamptz,
  notified_at timestamptz,
  recipients int not null default 0
);
create index if not exists articles_published on public.articles (status, published_at desc);

create or replace function public.articles_touch() returns trigger
language plpgsql set search_path = public as $$
begin
  new.updated_at := now();
  if new.status = 'published' and new.published_at is null then new.published_at := now(); end if;
  if tg_op = 'INSERT' then new.author_id := coalesce(new.author_id, auth.uid()); end if;
  return new;
end $$;
drop trigger if exists articles_touch on public.articles;
create trigger articles_touch before insert or update on public.articles
  for each row execute function public.articles_touch();

-- The مشرف العام reads and writes them all; parents read the published ones.
alter table public.articles enable row level security;
drop policy if exists articles_read on public.articles;
create policy articles_read on public.articles for select using (
  has_role('advisor') or (status = 'published' and has_role('parent')));
drop policy if exists articles_advisor_insert on public.articles;
create policy articles_advisor_insert on public.articles for insert with check (has_role('advisor'));
drop policy if exists articles_advisor_update on public.articles;
create policy articles_advisor_update on public.articles for update
  using (has_role('advisor')) with check (has_role('advisor'));
grant select, insert, update on public.articles to authenticated;
-- Deletes go through delete_article, which also takes its notifications out of every bell.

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
  perform queue_notification(people_ids, 'article', 'مقال جديد: ' || a.title,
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

-- Removes an article and its notifications from every bell. The app removes its pictures.
create or replace function public.delete_article(p_id uuid)
returns void
language plpgsql
security definer
set search_path to 'public'
as $function$
begin
  if not has_role('advisor') then
    raise exception 'only a general supervisor can delete articles' using errcode = '42501';
  end if;
  delete from notification_outbox where kind = 'article' and data->>'article_id' = p_id::text;
  delete from articles where id = p_id;
end $function$;
revoke execute on function public.delete_article(uuid) from public, anon;
grant execute on function public.delete_article(uuid) to authenticated;

-- Pictures ------------------------------------------------------------------------------------

-- Whether the caller may see the pictures under folder [folder] (an article id).
create or replace function public.can_read_article_files(folder text) returns boolean
language sql stable security definer set search_path = public as $$
  select has_role('advisor') or (has_role('parent') and exists (
    select 1 from articles where id::text = folder and status = 'published'))
$$;
revoke execute on function public.can_read_article_files(text) from public, anon;
grant execute on function public.can_read_article_files(text) to authenticated;

-- Private bucket: the app shows pictures through short-lived signed links.
do $$ begin
  if to_regclass('storage.buckets') is null then
    return; -- plain Postgres, as in supabase/tests/run_local.sh
  end if;

  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('article-images', 'article-images', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
  on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

  drop policy if exists article_images_read on storage.objects;
  create policy article_images_read on storage.objects for select to authenticated
    using (bucket_id = 'article-images' and public.can_read_article_files((storage.foldername(name))[1]));
  drop policy if exists article_images_advisor_insert on storage.objects;
  create policy article_images_advisor_insert on storage.objects for insert to authenticated
    with check (bucket_id = 'article-images' and public.has_role('advisor'));
  drop policy if exists article_images_advisor_update on storage.objects;
  create policy article_images_advisor_update on storage.objects for update to authenticated
    using (bucket_id = 'article-images' and public.has_role('advisor'))
    with check (bucket_id = 'article-images' and public.has_role('advisor'));
  drop policy if exists article_images_advisor_delete on storage.objects;
  create policy article_images_advisor_delete on storage.objects for delete to authenticated
    using (bucket_id = 'article-images' and public.has_role('advisor'));
end $$;
