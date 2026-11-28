-- People now also get the notifications about their own actions. Until now the person who
-- made a change was always left out, so an account with several roles (مشرف عام and parent,
-- مؤطر and مشرف فئة) never heard about what it did itself, and testing on one account showed
-- nothing. Conversations stay as they were: a note, reply or like never notifies its writer.
-- Only the "who is left out" conditions change; every function is otherwise as before.

CREATE OR REPLACE FUNCTION public.queue_group_notification(g uuid, s uuid, kind text, verb text, body text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  insert into notification_outbox (recipient_id, kind, title, body, data)
  select cp.parent_id, kind, verb || ' · ' || split_part(c.full_name, ' ', 1), body,
         jsonb_build_object('session_id', s, 'child_id', c.id)
  from child_groups cg
  join children c on c.id = cg.child_id
  join child_parents cp on cp.child_id = c.id
  where cg.group_id = g and cg.to_date is null
$function$;

CREATE OR REPLACE FUNCTION public.queue_session_notification()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  kind text;
  verb text;
begin
  if coalesce(current_setting('raeed.quiet', true), '') = 'on' then
    return new;
  end if;
  if tg_op = 'INSERT' then
    kind := 'session_created'; verb := 'حصة جديدة';
  elsif new.status = 'cancelled' and old.status <> 'cancelled' then
    kind := 'session_cancelled'; verb := 'حصة ملغاة';
  elsif (new.session_date, new.start_time, new.end_time, new.place, new.floor, new.address, new.pickup_time, new.pickup_place)
        is distinct from
        (old.session_date, old.start_time, old.end_time, old.place, old.floor, old.address, old.pickup_time, old.pickup_place) then
    kind := 'session_changed'; verb := 'تغيير موعد';
  else
    return new;
  end if;

  insert into notification_outbox (recipient_id, kind, title, body, data)
  select cp.parent_id, kind,
         verb || ' · ' || split_part(c.full_name, ' ', 1),
         new.title || ' · ' || to_char(new.session_date, 'DD/MM') || ' · ' || to_char(new.start_time, 'HH24:MI')
           || case when tg_op = 'UPDATE' and kind = 'session_changed' and new.start_time <> old.start_time
                   then ' بدل ' || to_char(old.start_time, 'HH24:MI') else '' end,
         jsonb_build_object('session_id', new.id, 'child_id', c.id)
  from child_groups cg
  join children c on c.id = cg.child_id
  join child_parents cp on cp.child_id = c.id
  where cg.group_id = new.group_id and cg.to_date is null;

  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.notify_sessions_deleted()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  x record;
  body text;
  plural boolean;
  gname text;
begin
  if coalesce(current_setting('raeed.quiet', true), '') = 'on' then
    return null;
  end if;
  for x in
    select g.group_id, count(*) n, min(g.session_date) d0, max(g.session_date) d1,
           (array_agg(g.title order by g.session_date, g.start_time))[1] t,
           (array_agg(g.start_time order by g.session_date, g.start_time))[1] st
    from gone g
    where g.status <> 'cancelled' and (g.session_date + g.end_time) at time zone 'Africa/Casablanca' > now()
    group by g.group_id
  loop
    select name into gname from groups where id = x.group_id;
    if gname is null then
      continue;
    end if;
    plural := x.n > 1;
    body := case when plural
      then x.t || ' · ' || x.n || ' حصص من ' || to_char(x.d0, 'DD/MM') || ' إلى ' || to_char(x.d1, 'DD/MM')
      else x.t || ' · ' || to_char(x.d0, 'DD/MM') || ' · ' || to_char(x.st, 'HH24:MI') end;
    insert into notification_outbox (recipient_id, kind, title, body, data)
    select cp.parent_id, 'session_cancelled',
           case when plural then 'حصص ملغاة · ' else 'حصة ملغاة · ' end || split_part(c.full_name, ' ', 1),
           body, jsonb_build_object('child_id', c.id)
    from child_groups cg
    join children c on c.id = cg.child_id
    join child_parents cp on cp.child_id = c.id
    where cg.group_id = x.group_id and cg.to_date is null;
    perform queue_notification(
      group_staff_ids(x.group_id) || case when has_role('advisor') then '{}'::uuid[] else advisor_ids() end,
      'session_cancelled', case when plural then 'حصص محذوفة · ' else 'حصة محذوفة · ' end || gname,
      body || coalesce(' · حذفها ' || actor_name(), ''),
      jsonb_build_object('group_id', x.group_id));
  end loop;
  return null;
end $function$;

CREATE OR REPLACE FUNCTION public.queue_homework_notification(p_homework uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  h homework;
begin
  select * into h from homework where id = p_homework;
  insert into notification_outbox (recipient_id, kind, title, body, data)
  select distinct cp.parent_id, 'homework_assigned', 'واجب جديد · ' || split_part(c.full_name, ' ', 1),
         left(homework_summary(h), 160) || ' · التسليم: ' || to_char(h.due_date, 'DD/MM'),
         jsonb_build_object('homework_id', h.id, 'child_id', c.id)
  from children c join child_parents cp on cp.child_id = c.id
  where homework_has_child(h.id, c.id);
  perform queue_notification(group_supervisor_ids(h.group_id), 'homework_assigned',
    'واجب جديد · ' || (select name from groups where id = h.group_id),
    left(homework_summary(h), 160) || ' · التسليم: ' || to_char(h.due_date, 'DD/MM') || ' · كلّف به ' || actor_name(),
    jsonb_build_object('homework_id', h.id, 'group_id', h.group_id));
end $function$;

CREATE OR REPLACE FUNCTION public.queue_homework_parents(h homework, p_children uuid[], p_kind text, p_verb text, p_body text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  insert into notification_outbox (recipient_id, kind, title, body, data)
  select distinct cp.parent_id, p_kind, p_verb || ' · ' || split_part(c.full_name, ' ', 1), p_body,
         jsonb_build_object('homework_id', h.id, 'child_id', c.id)
  from children c join child_parents cp on cp.child_id = c.id
  where c.id = any(p_children)
$function$;

CREATE OR REPLACE FUNCTION public.queue_activity_notification(p_activity uuid, p_kind text, p_verb text, p_body text, p_advisors boolean DEFAULT false)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  d jsonb := jsonb_build_object('activity_id', p_activity);
begin
  insert into notification_outbox (recipient_id, kind, title, body, data)
  select distinct cp.parent_id, p_kind, p_verb || ' · ' || split_part(c.full_name, ' ', 1), p_body,
         d || jsonb_build_object('child_id', c.id)
  from activity_groups ag
  join child_groups cg on cg.group_id = ag.group_id and cg.to_date is null
  join children c on c.id = cg.child_id
  join child_parents cp on cp.child_id = c.id
  where ag.activity_id = p_activity;

  insert into notification_outbox (recipient_id, kind, title, body, data)
  select r.person_id, p_kind, p_verb || ' · ' || (
           select string_agg(g.name, '، ' order by g.name)
           from activity_groups x join groups g on g.id = x.group_id where x.activity_id = p_activity),
         p_body, d
  from (
    select gi.person_id from activity_groups ag join group_instructors gi on gi.group_id = ag.group_id
    where ag.activity_id = p_activity
    union
    select gs.person_id from activity_groups ag join group_supervisors gs on gs.group_id = ag.group_id
    where ag.activity_id = p_activity
    union
    select pr.person_id from person_roles pr where p_advisors and pr.role = 'advisor'
  ) r;
end $function$;

CREATE OR REPLACE FUNCTION public.queue_staff_notification(p_session uuid, p_kind text, p_title text, p_body text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  insert into notification_outbox (recipient_id, kind, title, body, data)
  select distinct r.person_id, p_kind, p_title, p_body, jsonb_build_object('session_id', p_session)
  from sessions s,
  lateral (
    select si.person_id from session_instructors si where si.session_id = s.id
    union
    select gi.person_id from group_instructors gi
    where gi.group_id = s.group_id and not exists (select 1 from session_instructors x where x.session_id = s.id)
  ) r
  where s.id = p_session
$function$;

CREATE OR REPLACE FUNCTION public.queue_advisor_notification(p_kind text, p_title text, p_body text, p_data jsonb, p_except uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  insert into notification_outbox (recipient_id, kind, title, body, data)
  select pr.person_id, p_kind, p_title, p_body, coalesce(p_data, '{}')
  from person_roles pr
  where pr.role = 'advisor'
$function$;

CREATE OR REPLACE FUNCTION public.queue_notification(p_people uuid[], p_kind text, p_title text, p_body text, p_data jsonb DEFAULT '{}'::jsonb, p_except uuid DEFAULT NULL::uuid)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  insert into notification_outbox (recipient_id, kind, title, body, data)
  select distinct x.p, p_kind, p_title, p_body, coalesce(p_data, '{}')
  from unnest(p_people) x(p)
  join people pe on pe.id = x.p
  where x.p is distinct from p_except
$function$;

CREATE OR REPLACE FUNCTION public.notify_session_observation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  s sessions;
  gname text;
  who text;
begin
  select * into s from sessions where id = new.session_id;
  select name into gname from groups where id = s.group_id;
  select first_name(full_name) into who from people where id = new.author_id;
  if s.id is null then
    return new;
  end if;
  perform queue_notification(session_runner_ids(s.id) || group_staff_ids(s.group_id) || advisor_ids(),
    'session_observation', 'ملاحظة على حصة ' || gname || coalesce(' · ' || nullif(who, ''), ''),
    s.title || ' · ' || to_char(s.session_date, 'DD/MM') || ' · ' || left(new.body, 140),
    jsonb_build_object('session_id', s.id, 'group_id', s.group_id, 'observation_id', new.id));
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.notify_child_note()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  kid text;
  who text;
  staff uuid[];
begin
  select first_name(full_name) into kid from children where id = new.child_id;
  select first_name(full_name) into who from people where id = new.author_id;
  select coalesce(array_agg(distinct p), '{}') into staff
  from child_groups cg, lateral unnest(group_staff_ids(cg.group_id)) p
  where cg.child_id = new.child_id and cg.to_date is null;
  perform queue_notification(staff || advisor_ids(), 'child_note',
    'ملاحظة على ' || coalesce(kid, 'طفل') || coalesce(' · ' || nullif(who, ''), ''),
    left(new.body, 180),
    jsonb_build_object('child_id', new.child_id, 'note_id', new.id));
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.notify_instructor_absence()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  t text;
  b text;
  d jsonb;
begin
  select 'غياب ' || coalesce(split_part(p.full_name, ' ', 1), 'مؤطر') || ' عن حصة ' || g.name,
         s.title || ' · ' || to_char(s.session_date, 'DD/MM') || ' ' || to_char(s.start_time, 'HH24:MI')
           || ' · ' || left(new.reason, 140),
         jsonb_build_object('session_id', s.id, 'group_id', s.group_id, 'person_id', new.person_id)
  into t, b, d
  from sessions s
  join groups g on g.id = s.group_id
  left join people p on p.id = new.person_id
  where s.id = new.session_id;
  if t is null then
    return new;
  end if;
  insert into notification_outbox (recipient_id, kind, title, body, data)
  select gs.person_id, 'instructor_absence', t, b, d
  from sessions s join group_supervisors gs on gs.group_id = s.group_id
  where s.id = new.session_id;
  perform queue_advisor_notification('instructor_absence', t, b, d);
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.notify_child_absent()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  s sessions;
  gname text;
begin
  if new.status <> 'absent' or (tg_op = 'UPDATE' and old.status = 'absent') then
    return new;
  end if;
  select * into s from sessions where id = new.session_id;
  if s.id is null or s.session_date < (now() at time zone 'Africa/Casablanca')::date - 1
     or exists (select 1 from child_absence_reports r where r.session_id = new.session_id and r.child_id = new.child_id) then
    return new;
  end if;
  select name into gname from groups where id = s.group_id;
  insert into notification_outbox (recipient_id, kind, title, body, data)
  select distinct cp.parent_id, 'child_absent', 'غياب ' || first_name(c.full_name) || ' عن الحصة',
         s.title || ' · ' || to_char(s.session_date, 'DD/MM') || ' ' || to_char(s.start_time, 'HH24:MI') || ' · ' || gname,
         jsonb_build_object('session_id', s.id, 'child_id', c.id)
  from children c join child_parents cp on cp.child_id = c.id
  where c.id = new.child_id;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.publish_announcement(p_title text, p_body text, p_audience text[] DEFAULT '{}'::text[])
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  a_id uuid;
  aud text[] := coalesce(p_audience, '{}');
  people_ids uuid[];
  n int;
  url text;
begin
  if not has_role('advisor') then
    raise exception 'only a general supervisor can publish announcements' using errcode = '42501';
  end if;
  -- Picking every role is the same as everyone.
  if aud @> array['parent', 'instructor', 'category_supervisor', 'advisor'] then aud := '{}'; end if;

  select coalesce(array_agg(p.id), '{}') into people_ids
  from people p
  where (aud = '{}' and exists (select 1 from person_roles r where r.person_id = p.id)
         or aud <> '{}' and aud && audience_roles(p.id));
  n := cardinality(people_ids);

  insert into announcements (title, body, audience, author_id, recipients)
  values (btrim(p_title), btrim(p_body), aud, auth.uid(), n)
  returning id into a_id;

  perform queue_notification(people_ids, 'announcement', 'إخبار عام: ' || btrim(p_title),
    left(btrim(p_body), 300), jsonb_build_object('announcement_id', a_id));

  -- The insert woke the sender once, and each run sends 200: wake it once more for every
  -- further 200, so a big audience gets the news now rather than over the next half hour.
  -- Runs claim their rows with skip locked, so they never send the same one twice.
  url := notification_sender_url();
  if n > 200 and url is not null and exists (select 1 from pg_extension where extname = 'pg_net') then
    for i in 1 .. (n - 1) / 200 loop
      execute $q$select net.http_post(url := $1, body := '{}'::jsonb,
        headers := '{"Content-Type": "application/json"}'::jsonb)$q$ using url;
    end loop;
  end if;
  return n;
end $function$;
