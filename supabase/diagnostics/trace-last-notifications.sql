-- RAEED OS: follow the last notifications step by step. Read-only. Run in the SQL Editor.
select * from (
  select 1 as n, 'own-actions migration run?' as step,
         case when (select prosrc from pg_proc where proname = 'queue_notification' limit 1) like '%auth.uid()%'
              then 'NO: run 20261206000000_notify_own_actions.sql' else 'yes' end as detail
  union all
  select 2, 'newest outbox rows (30 min)',
         coalesce((select string_agg(format('%s to %s %s at %s: %s',
                    o.kind, p.full_name, p.phone, to_char(o.created_at, 'HH24:MI:SS'),
                    case when o.sent_at is null then 'WAITING'
                         else 'sent, phones reached ' || coalesce(o.devices_reached, 0) end), E'\n' order by o.created_at desc)
                   from notification_outbox o join people p on p.id = o.recipient_id
                   where o.created_at > now() - interval '30 minutes'), 'NONE queued in the last 30 minutes')
  union all
  select 3, 'phones registered',
         (select string_agg(format('%s %s, %s, token …%s, updated %s', p.full_name, p.phone, d.platform,
                  right(d.push_token, 8), to_char(d.updated_at, 'YYYY-MM-DD HH24:MI')), E'\n' order by d.updated_at desc)
          from devices d join people p on p.id = d.person_id)
  union all
  select 4, 'send-notifications replies (30 min)',
         coalesce((select string_agg(format('%s HTTP %s %s', to_char(created, 'HH24:MI:SS'), coalesce(status_code::text, 'error'),
                    left(coalesce(content::text, error_msg, ''), 200)), E'\n' order by created desc)
                   from net._http_response where created > now() - interval '30 minutes'), 'NO calls in the last 30 minutes')
) x order by n;
