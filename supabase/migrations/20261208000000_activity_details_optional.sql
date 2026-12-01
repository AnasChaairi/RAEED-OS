-- «تفاصيل النشاط» (was «المواد»): a planned activity can carry plain text details with no
-- link. The link stays optional; when there is one it must still start with https://.
-- Safe to run more than once.

alter table public.materials alter column url drop not null;
