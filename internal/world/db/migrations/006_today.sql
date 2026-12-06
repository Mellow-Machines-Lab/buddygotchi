-- The Today board: each buddy's XP on its own day, which starts at 5:00 its
-- local time as the Mac's does, and the crown for the first of a day once
-- that day has ended everywhere.

-- A buddy's XP on one of its own days, as it last said: kept a week, for
-- the crown.
create table buddy_own_days (
  buddy uuid not null references buddies on delete cascade,
  day   date not null,           -- the buddy's own day
  xp    int  not null check (xp >= 0),
  primary key (buddy, day)
);
create index buddy_own_days_day on buddy_own_days (day);

-- A day closed once: its first buddy, if any had XP. The row is written
-- in the same transaction as the ranking.
create table day_crowns (
  day   date primary key,
  buddy uuid references buddies on delete set null,
  xp    int not null default 0,
  closed_at timestamptz not null default now()
);
