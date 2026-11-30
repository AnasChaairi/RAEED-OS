-- Request from anas (2026-11-30): «معلوماتي», a space where each مؤطر fills in and edits
-- their own information, so the academy knows its instructors and can follow their
-- training:
--   سنة الالتحاق بالأكاديمية   joined_year
--   مجال العمل أو الدراسة       work_field
--   الجلسة / المجلس             council
--   الاهتمامات                  interests
--   احتياجات التدريب            training_needs
-- The full name (people.full_name) and the current فئة (group_instructors) are not stored
-- here: the app shows them from the account, so they follow the general supervisor's changes.
--
-- Who reads it: the instructor, the مشرف الفئة of a فئة they teach in now, and every
-- مشرف عام. Only the instructor writes it.

create table if not exists public.instructor_profiles (
  person_id uuid primary key references public.people (id) on delete cascade,
  joined_year smallint check (joined_year between 1950 and 2100),
  work_field text check (char_length(work_field) <= 300),
  council text check (char_length(council) <= 300),
  interests text check (char_length(interests) <= 1500),
  training_needs text check (char_length(training_needs) <= 1500),
  updated_at timestamptz not null default now()
);

create or replace function public.touch_instructor_profile() returns trigger
language plpgsql set search_path = public as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists instructor_profiles_touch on public.instructor_profiles;
create trigger instructor_profiles_touch before update on public.instructor_profiles
  for each row execute function public.touch_instructor_profile();

-- The caller supervises a فئة that [p] teaches in.
create or replace function public.supervises_instructor(p uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from group_instructors gi join group_supervisors gs on gs.group_id = gi.group_id
    where gi.person_id = p and gs.person_id = auth.uid())
$$;
revoke execute on function public.supervises_instructor(uuid) from public, anon;
grant execute on function public.supervises_instructor(uuid) to authenticated;

alter table public.instructor_profiles enable row level security;

drop policy if exists instructor_profiles_read on public.instructor_profiles;
create policy instructor_profiles_read on public.instructor_profiles for select using (
  person_id = auth.uid() or has_role('advisor') or supervises_instructor(person_id));

drop policy if exists instructor_profiles_insert on public.instructor_profiles;
create policy instructor_profiles_insert on public.instructor_profiles for insert
  with check (person_id = auth.uid() and has_role('instructor'));

drop policy if exists instructor_profiles_update on public.instructor_profiles;
create policy instructor_profiles_update on public.instructor_profiles for update
  using (person_id = auth.uid()) with check (person_id = auth.uid());

grant select, insert, update on public.instructor_profiles to authenticated;
