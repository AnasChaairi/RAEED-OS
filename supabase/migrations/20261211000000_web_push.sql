-- Web push for the browser version of RAEED OS (iPhone Home Screen app, iOS 16.4+).
-- The web app registers its Firebase token with platform 'web'; the send-notifications
-- function sends to it like any phone.
alter table public.devices drop constraint if exists devices_platform_check;
alter table public.devices
  add constraint devices_platform_check check (platform in ('android', 'ios', 'web'));
