-- RAEED OS: notifications health check. Read-only, changes nothing.
-- Paste into Supabase > SQL Editor on project ezqmiwqpiinxuqjvgiye and press Run.
-- Each row is one check: ok / PROBLEM, with details.

with
outbox as (
  select count(*) filter (where created_at > now() - interval '24 hours') as day_total,
         count(*) filter (where created_at > now() - interval '24 hours' and sent_at is null) as day_waiting,
         count(*) filter (where created_at > now() - interval '24 hours' and sent_at is not null and coalesce(devices_reached, 0) = 0) as day_no_phone,
         count(*) filter (where created_at > now() - interval '24 hours' and devices_reached > 0) as day_pushed,
         max(created_at) as last_row
  from public.notification_outbox
),
net_calls as (
  select status_code, count(*) as n, max(created) as last_at,
         (array_agg(left(coalesce(content::text, error_msg, ''), 160) order by created desc))[1] as last_reply
  from net._http_response
  where created > now() - interval '6 hours'
  group by status_code
),
checks as (
  select 1 as n, 'migration in_app_notifications (bell)' as check_name,
         case when exists (select 1 from information_schema.columns where table_schema = 'public'
                           and table_name = 'notification_outbox' and column_name = 'read_at')
              then 'ok' else 'PROBLEM' end as status,
         'run 20261128000000_in_app_notifications.sql if PROBLEM' as detail
  union all
  select 2, 'migration role_notifications',
         case when to_regprocedure('public.queue_notification(uuid[],text,text,text,jsonb,uuid)') is not null
              then 'ok' else 'PROBLEM' end,
         'run 20261204000000_role_notifications.sql if PROBLEM'
  union all
  select 3, 'migration announcements',
         case when to_regclass('public.announcements') is not null then 'ok' else 'PROBLEM' end,
         'run 20261205000000_announcements.sql if PROBLEM'
  union all
  select 4, 'pg_net and pg_cron extensions',
         case when (select count(*) from pg_extension where extname in ('pg_net', 'pg_cron')) = 2
              then 'ok' else 'PROBLEM' end,
         coalesce((select string_agg(extname, ', ') from pg_extension where extname in ('pg_net', 'pg_cron')), 'none installed')
  union all
  select 5, 'Vault secret project_url',
         case when public.notification_sender_url() is not null then 'ok' else 'PROBLEM' end,
         coalesce(public.notification_sender_url(), 'missing: nothing ever wakes send-notifications')
  union all
  select 6, 'cron jobs',
         case when exists (select 1 from cron.job where jobname = 'send-notifications' and active)
              then 'ok' else 'PROBLEM' end,
         coalesce((select string_agg(jobname || case when active then '' else ' (off)' end, ', ' order by jobname) from cron.job), 'none')
  union all
  select 7, 'outbox, last 24 hours',
         case when day_total = 0 then 'PROBLEM' when day_waiting > 0 then 'PROBLEM' else 'ok' end,
         format('%s queued, %s pushed to a phone, %s sent but no phone registered, %s still waiting. Newest row: %s',
                day_total, day_pushed, day_no_phone, day_waiting, coalesce(last_row::text, 'never'))
  from outbox
  union all
  select 8, 'registered phones (devices)',
         case when (select count(*) from public.devices) > 0 then 'ok' else 'PROBLEM' end,
         format('%s phones for %s people, newest %s',
                (select count(*) from public.devices), (select count(distinct person_id) from public.devices),
                coalesce((select max(updated_at)::text from public.devices), 'never'))
  union all
  select 9, 'calls to send-notifications, last 6 hours',
         case when not exists (select 1 from net_calls) then 'PROBLEM'
              when exists (select 1 from net_calls where status_code is distinct from 200) then 'PROBLEM'
              when exists (select 1 from net_calls where last_reply like '%"configured":false%') then 'PROBLEM'
              else 'ok' end,
         coalesce((select string_agg(format('HTTP %s x%s, last reply: %s', coalesce(status_code::text, 'error'), n, last_reply), ' | ')
                   from net_calls), 'no calls at all')
)
select n, check_name, status, detail from checks
union all
select 100 + row_number() over (order by o.created_at desc), 'recent: ' || o.kind,
       case when o.sent_at is null then 'waiting' when coalesce(o.devices_reached, 0) = 0 then 'no phone' else 'pushed' end,
       format('to %s at %s, phones reached %s, read in bell %s', p.phone, o.created_at, coalesce(o.devices_reached, 0),
              case when to_jsonb(o)->>'read_at' is null then 'no' else 'yes' end)
from (select * from public.notification_outbox order by created_at desc limit 10) o
left join public.people p on p.id = o.recipient_id
order by n;
