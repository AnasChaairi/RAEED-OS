-- Request from anas (2026-12-08): the مشرف الفئة records that a مؤطر is absent from a حصة
-- (نشاط) of their فئة, with an optional reason. It goes in the same instructor_absences table
-- as the instructor's own notices, so presence, the instructor's record and the statistics
-- count it the same way. reported_by tells the two apart (null on older rows = the
-- instructor themself).

-- Columns -------------------------------------------------------------------------------------

alter table public.instructor_absences
  add column if not exists reported_by uuid references public.people (id) on delete set null default auth.uid();

-- The reason becomes optional (the app still asks instructors for one).
alter table public.instructor_absences alter column reason drop not null;
alter table public.instructor_absences drop constraint if exists instructor_absences_reason_check;
alter table public.instructor_absences add constraint instructor_absences_reason_check
  check (reason is null or length(btrim(reason)) between 1 and 500);

-- Access --------------------------------------------------------------------------------------

-- Whether [p] runs session [s]: picked for it, or nobody was picked and they teach its group.
create or replace function public.person_runs_session(s uuid, p uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select case
    when exists (select 1 from session_instructors where session_id = s)
      then exists (select 1 from session_instructors where session_id = s and person_id = p)
    else exists (select 1 from sessions x join group_instructors gi on gi.group_id = x.group_id
                 where x.id = s and gi.person_id = p)
  end
$$;
revoke execute on function public.person_runs_session(uuid, uuid) from public, anon;
grant execute on function public.person_runs_session(uuid, uuid) to authenticated;

-- The instructor's own notice: as before, and it must carry a reason.
drop policy if exists ia_insert on public.instructor_absences;
create policy ia_insert on public.instructor_absences for insert with check (
  person_id = auth.uid()
  and reported_by is not distinct from auth.uid()
  and reason is not null
  and runs_session(session_id)
  and exists (select 1 from sessions s where s.id = session_id and s.status <> 'cancelled'
              and (s.session_date + s.end_time) at time zone 'Africa/Casablanca' > now()));

-- The supervisor's record: for an instructor who runs a session of their فئة that is not
-- cancelled, before or after it took place.
drop policy if exists ia_insert_supervisor on public.instructor_absences;
create policy ia_insert_supervisor on public.instructor_absences for insert with check (
  reported_by = auth.uid()
  and person_id <> auth.uid()
  and person_runs_session(session_id, person_id)
  and exists (select 1 from sessions s where s.id = session_id and s.status <> 'cancelled'
              and supervises_group(s.group_id)));

-- Taking it back: the instructor, only their own notice, before the session ends.
drop policy if exists ia_delete on public.instructor_absences;
create policy ia_delete on public.instructor_absences for delete using (
  person_id = auth.uid()
  and (reported_by is null or reported_by = auth.uid())
  and exists (select 1 from sessions s where s.id = session_id
              and (s.session_date + s.end_time) at time zone 'Africa/Casablanca' > now()));

-- A supervisor of the فئة removes a record a supervisor made (a mistake), at any time.
drop policy if exists ia_delete_supervisor on public.instructor_absences;
create policy ia_delete_supervisor on public.instructor_absences for delete using (
  reported_by is not null and reported_by <> person_id
  and exists (select 1 from sessions s where s.id = session_id and supervises_group(s.group_id)));

-- Notifications -------------------------------------------------------------------------------

-- A new absence: the فئة's supervisors and the مشرف عام, as before. When a supervisor
-- recorded it, the instructor hears of it too.
create or replace function public.notify_instructor_absence() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  t text;
  b text;
  d jsonb;
  g uuid;
  by_supervisor boolean := new.reported_by is not null and new.reported_by <> new.person_id;
begin
  select 'غياب ' || coalesce(nullif(first_name(p.full_name), ''), 'مؤطر') || ' عن حصة ' || gr.name,
         s.title || ' · ' || to_char(s.session_date, 'DD/MM') || ' ' || to_char(s.start_time, 'HH24:MI')
           || coalesce(' · ' || left(new.reason, 140), '')
           || case when by_supervisor then ' · سجّله مشرف الفئة' else '' end,
         jsonb_build_object('session_id', s.id, 'group_id', s.group_id, 'person_id', new.person_id),
         s.group_id
  into t, b, d, g
  from sessions s
  join groups gr on gr.id = s.group_id
  left join people p on p.id = new.person_id
  where s.id = new.session_id;
  if t is null then
    return new;
  end if;
  perform queue_notification(group_supervisor_ids(g) || advisor_ids(), 'instructor_absence', t, b, d);
  if by_supervisor then
    perform queue_notification(array[new.person_id], 'instructor_absence',
      'سجّل مشرف الفئة غيابك', b, d);
  end if;
  return new;
end $$;
revoke execute on function public.notify_instructor_absence() from public, anon, authenticated;

-- A notice taken back. An instructor's (before the session ends): «سيحضر …» as before. A
-- supervisor's record removed: the same people, and the instructor, hear it was cancelled.
create or replace function public.notify_instructor_absence_cancelled() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  s sessions;
  gname text;
  who text;
  when_ text;
  d jsonb;
begin
  select * into s from sessions where id = old.session_id;
  if s.id is null or s.status = 'cancelled' then
    return old;
  end if;
  select name into gname from groups where id = s.group_id;
  select first_name(full_name) into who from people where id = old.person_id;
  if who is null then
    return old;
  end if;
  when_ := s.title || ' · ' || to_char(s.session_date, 'DD/MM') || ' ' || to_char(s.start_time, 'HH24:MI');
  d := jsonb_build_object('session_id', s.id, 'group_id', s.group_id, 'person_id', old.person_id);
  if old.reported_by is not null and old.reported_by <> old.person_id then
    perform queue_notification(group_supervisor_ids(s.group_id) || advisor_ids() || array[old.person_id],
      'instructor_absence_cancelled', 'أُلغي تسجيل غياب ' || coalesce(nullif(who, ''), 'المؤطر') || ' عن حصة ' || gname,
      when_ || ' · ألغاه مشرف الفئة', d);
    return old;
  end if;
  if (s.session_date + s.end_time) at time zone 'Africa/Casablanca' <= now() then
    return old;
  end if;
  perform queue_notification(group_supervisor_ids(s.group_id) || advisor_ids(),
    'instructor_absence_cancelled', 'سيحضر ' || coalesce(nullif(who, ''), 'المؤطر') || ' حصة ' || gname,
    when_ || ' · تراجع عن الغياب', d, old.person_id);
  return old;
end $$;
revoke execute on function public.notify_instructor_absence_cancelled() from public, anon, authenticated;
