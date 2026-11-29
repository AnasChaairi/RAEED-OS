-- RAEED OS: who got a notification in the last 2 hours, and as what (ولي أمر or طاقم).
-- Read-only. Run it in the Supabase SQL Editor right after a test edit (for example after
-- assigning an instructor to a حصة), then look for the parent's and the instructor's names.
select to_char(o.created_at at time zone 'Africa/Casablanca', 'HH24:MI:SS') as "الوقت",
       p.full_name as "المستلم",
       case when o.data ? 'child_id' and exists (
              select 1 from child_parents cp
              where cp.parent_id = o.recipient_id and cp.child_id = (o.data ->> 'child_id')::uuid)
            then 'كولي أمر'
            else 'كمؤطر / مشرف' end as "بصفته",
       o.kind as "النوع",
       o.title as "العنوان",
       o.body as "النص",
       case when o.sent_at is null then 'في الانتظار'
            else 'أُرسل · هواتف: ' || coalesce(o.devices_reached, 0) end as "الحالة"
from notification_outbox o
join people p on p.id = o.recipient_id
where o.created_at > now() - interval '2 hours'
order by o.created_at desc, p.full_name;
