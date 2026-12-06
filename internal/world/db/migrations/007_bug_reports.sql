-- Bug reports a Mac sends when its person asks it to: what they wrote, the
-- app's own account of itself, and the snapshot (a zip of Boop's logs,
-- settings and memory). Emailed to the team when it arrives; kept here too,
-- so a mail that failed loses nothing.
create table bug_reports (
  id          uuid primary key,
  at          timestamptz not null default now(),
  ip_hash     bytea not null,              -- HMAC-SHA256 of the address, with IP_SALT, for the limit
  note        text not null default '',    -- what the person wrote
  contact     text not null default '',    -- how to reach them, if they said
  meta        jsonb not null default '{}', -- the app's about.json
  snapshot    bytea not null,              -- the zip
  bytes       int not null,
  emailed_at  timestamptz,                 -- when the mail went
  email_error text                         -- why it didn't
);
create index bug_reports_at on bug_reports (at);
create index bug_reports_ip_hash on bug_reports (ip_hash, at);
