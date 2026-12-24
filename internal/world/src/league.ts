// The weekly league (documentation/behaviour.md#growth): one league for everyone, a week
// from Monday 00:00 UTC, ranked by the week's XP, a tie to the buddy that
// joined first. A week that has ended is closed once: each buddy's place is
// kept, and the top three get medals that stay.
//
// Seeds (src/seeds.ts) count as any buddy; their XP comes from the time.

import type { Db } from "./db.js";
import { AWAKE_WITHIN_MS, LEAGUE_ROWS, RESULTS_KEPT_WEEKS } from "./limits.js";
import { shownName } from "./names.js";
import { regionOf, type Region } from "./regions.js";
import { daysFrom, seedActivity, seedDay, seedXp } from "./seeds.js";
import type { Activity } from "./world.js";

const DAY_MS = 86_400_000;

/** The UTC day of `now`, YYYY-MM-DD. */
export const dayOf = (now: number) => new Date(now).toISOString().slice(0, 10);
/** The Monday of the week `day` is in. */
export function weekOf(day: string): string {
  const t = Date.parse(`${day}T00:00:00Z`);
  const back = (new Date(t).getUTCDay() + 6) % 7;
  return dayOf(t - back * DAY_MS);
}
/** `day` moved by `n` days. */
export const addDays = (day: string, n: number) => dayOf(Date.parse(`${day}T00:00:00Z`) + n * DAY_MS);
/** When the week of Monday `week` ends: the next Monday, 00:00 UTC. */
export const endOf = (week: string) => Date.parse(`${addDays(week, 7)}T00:00:00Z`);

/** A buddy's own day starts at 5:00 its local time, as the Mac's does. */
const OWN_DAY_STARTS_MS = 5 * 3_600_000;
/** The own day of a buddy at `utcOffset` minutes at `now`. */
export const ownDay = (now: number, utcOffset: number | null) => dayOf(now + (utcOffset ?? 0) * 60_000 - OWN_DAY_STARTS_MS);
/** The latest own day that has ended everywhere at `now`: UTC-12 ends it last, at 17:00 UTC the next day. */
export const endedEverywhere = (now: number) => addDays(dayOf(now - 12 * 3_600_000 - OWN_DAY_STARTS_MS), -1);

export interface Standing {
  id: string;
  name: string;
  level: number;
  color: number;
  activity: Activity;
  utc_offset: number | null;
  xp_week: number;
  created: number;
  seed: boolean;
}

interface BuddyRow {
  id: string;
  name: string;
  name_ok: boolean;
  reports: number;
  level: number;
  color: number;
  utc_offset: number | null;
  activity: Activity;
  created: number;
  seed: boolean;
  seed_strength: number | null;
  xp: number;
}

/** Every buddy's XP in the week of Monday `week`, as of `now`, in order: the most first, a tie to the first joined. */
export async function standings(db: Db, week: string, now: number): Promise<Standing[]> {
  const last = addDays(week, 6);
  const rows = await db.query<BuddyRow>(
    `select b.id::text as id, b.name, b.name_ok, b.reports, b.level, b.color, b.utc_offset, b.seed, b.seed_strength,
            case when b.seed or b.seen_at >= now() - make_interval(secs => $3) then b.activity else 'asleep' end as activity,
            (extract(epoch from b.created_at) * 1000)::float8 as created,
            coalesce((select sum(d.xp) from buddy_days d where d.buddy = b.id and d.day between $1::date and $2::date), 0)::int as xp
       from buddies b`,
    [week, last, AWAKE_WITHIN_MS / 1000],
  );
  const out = rows.map((b): Standing => {
    const offset = b.utc_offset ?? 0;
    return {
      id: b.id,
      name: shownName(b),
      level: b.level,
      color: b.color,
      utc_offset: b.utc_offset,
      activity: b.seed ? seedActivity(b.id, offset, now) : b.activity,
      xp_week: b.seed ? seedXp(b.id, b.seed_strength ?? 300, offset, week, last, now) : b.xp,
      created: b.created,
      seed: b.seed,
    };
  });
  return out.sort((a, b) => b.xp_week - a.xp_week || a.created - b.created || a.id.localeCompare(b.id));
}

/**
 * Closes the week before `now`'s, once: its places for every buddy with XP,
 * and medals for the top three. Safe to call on every request: a second
 * call finds the week closed and does nothing. Returns whether it closed one.
 */
export async function closeWeek(db: Db, now: number): Promise<boolean> {
  const week = addDays(weekOf(dayOf(now)), -7);
  const [any] = await db.query<{ n: number }>("select count(*)::int as n from buddies");
  if (!any.n) return false;
  const closed = await db.transaction(async (tx) => {
    const claimed = await tx.query("insert into league_weeks (week) values ($1::date) on conflict do nothing returning week", [week]);
    if (!claimed.length) return false;
    const ranked = (await standings(tx, week, endOf(week))).filter((s) => s.xp_week > 0);
    for (const [i, s] of ranked.entries()) {
      await tx.query("insert into league_results (week, league, buddy, place, xp) values ($1::date, 1, $2, $3, $4)", [
        week, s.id, i + 1, s.xp_week,
      ]);
      if (i < 3) await tx.query("insert into medals (buddy, week, place) values ($1, $2::date, $3)", [s.id, week, i + 1]);
    }
    await tx.query("delete from league_results where week < $1::date", [addDays(week, -7 * (RESULTS_KEPT_WEEKS - 1))]);
    return true;
  });
  return closed;
}

export interface TodayStanding {
  id: string;
  name: string;
  level: number;
  color: number;
  utc_offset: number | null;
  activity: Activity;
  xp_today: number;
  created: number;
}

/**
 * Every buddy's XP on its own day at `now`, in order: the most first, a tie
 * to the first joined. A buddy whose last day said isn't today has none yet.
 */
export async function todayStandings(db: Db, now: number): Promise<TodayStanding[]> {
  const rows = await db.query<BuddyRow & { xp_day: string | null }>(
    `select b.id::text as id, b.name, b.name_ok, b.reports, b.level, b.color, b.utc_offset, b.seed, b.seed_strength,
            case when b.seed or b.seen_at >= now() - make_interval(secs => $1) then b.activity else 'asleep' end as activity,
            (extract(epoch from b.created_at) * 1000)::float8 as created,
            to_char(b.xp_day, 'YYYY-MM-DD') as xp_day, b.xp_today as xp
       from buddies b`,
    [AWAKE_WITHIN_MS / 1000],
  );
  const out = rows.map((b): TodayStanding => {
    const offset = b.utc_offset ?? 0;
    const day = ownDay(now, b.utc_offset);
    return {
      id: b.id,
      name: shownName(b),
      level: b.level,
      color: b.color,
      utc_offset: b.utc_offset,
      activity: b.seed ? seedActivity(b.id, offset, now) : b.activity,
      xp_today: b.seed ? seedDay(b.id, b.seed_strength ?? 300, offset, day, now).xp : b.xp_day === day ? b.xp : 0,
      created: b.created,
    };
  });
  return out.sort((a, b) => b.xp_today - a.xp_today || a.created - b.created || a.id.localeCompare(b.id));
}

/**
 * Closes the latest own day that has ended everywhere, once: its crown goes
 * to the buddy with the most XP that day, a tie to the first joined; none
 * when nobody earned. Safe on every request. Returns whether it closed one.
 */
export async function closeDay(db: Db, now: number): Promise<boolean> {
  const day = endedEverywhere(now);
  return db.transaction(async (tx) => {
    const claimed = await tx.query("insert into day_crowns (day) values ($1::date) on conflict do nothing returning day", [day]);
    if (!claimed.length) return false;
    const real = await tx.query<{ id: string; xp: number; created: number }>(
      `select b.id::text as id, d.xp, (extract(epoch from b.created_at) * 1000)::float8 as created
         from buddy_own_days d join buddies b on b.id = d.buddy where d.day = $1::date and d.xp > 0 and not b.seed`,
      [day],
    );
    const seeds = await tx.query<{ id: string; seed_strength: number | null; utc_offset: number | null; created: number }>(
      "select id::text as id, seed_strength, utc_offset, (extract(epoch from created_at) * 1000)::float8 as created from buddies where seed",
    );
    // A seed's whole day: as of well after it ended.
    const after = Date.parse(`${addDays(day, 2)}T00:00:00Z`);
    const all = [
      ...real,
      ...seeds.map((s) => ({ id: s.id, xp: seedDay(s.id, s.seed_strength ?? 300, s.utc_offset ?? 0, day, after).xp, created: s.created })),
    ].filter((s) => s.xp > 0).sort((a, b) => b.xp - a.xp || a.created - b.created || a.id.localeCompare(b.id));
    if (all.length) await tx.query("update day_crowns set buddy = $2, xp = $3 where day = $1::date", [day, all[0].id, all[0].xp]);
    return true;
  });
}

/** The crown of the latest day that has ended everywhere, if a buddy holds it. */
export async function crown(db: Db, now: number) {
  const [row] = await db.query<{ day: string; id: string; name: string; name_ok: boolean; reports: number; xp: number }>(
    `select to_char(c.day, 'YYYY-MM-DD') as day, b.id::text as id, b.name, b.name_ok, b.reports, c.xp
       from day_crowns c join buddies b on b.id = c.buddy where c.day = $1::date`,
    [endedEverywhere(now)],
  );
  return row ? { day: row.day, id: row.id, name: shownName(row), xp: row.xp } : null;
}

/** A buddy's medals: how many of each. */
export async function medalsOf(db: Db, id: string) {
  const medals = { gold: 0, silver: 0, bronze: 0 };
  for (const m of await db.query<{ place: number; n: number }>(
    "select place, count(*)::int as n from medals where buddy = $1 group by place",
    [id],
  )) {
    medals[(["gold", "silver", "bronze"] as const)[m.place - 1]] = m.n;
  }
  return medals;
}

/** A buddy's place last week, if it had one. */
export async function lastWeek(db: Db, buddy: string, now: number) {
  const week = addDays(weekOf(dayOf(now)), -7);
  const [row] = await db.query<{ place: number; xp: number; of: number }>(
    `select r.place, r.xp, (select count(*)::int from league_results o where o.week = r.week and o.league = r.league) as of
       from league_results r where r.week = $1::date and r.buddy = $2`,
    [week, buddy],
  );
  return row ? { week, place: row.place, xp: row.xp, of: row.of } : null;
}

export interface League {
  week: string;
  ends_at: string;
  total: number;
  awake: number;
  with_xp: number;
  rows: { place: number; id: string; name: string; level: number; color: number; utc_offset: number | null; activity: Activity; xp_week: number }[];
  me?: {
    place: number;
    xp_week: number;
    top_percent: number | null;
    ahead: { id: string; name: string; by: number } | null;
    behind: { id: string; name: string; by: number } | null;
  };
  last_week?: { week: string; place: number; xp: number; of: number } | null;
  /** The Today board: each buddy's XP on its own day, and the crown of the last day that ended everywhere. */
  today: {
    with_xp: number;
    rows: { place: number; id: string; name: string; level: number; color: number; utc_offset: number | null; activity: Activity; xp_today: number }[];
    crown: { day: string; id: string; name: string; xp: number } | null;
    me?: {
      place: number;
      xp_today: number;
      ahead: { id: string; name: string; by: number } | null;
      behind: { id: string; name: string; by: number } | null;
    };
  };
}

/** The current week's league, as `me` sees it (none: anyone's). */
export async function league(db: Db, now: number, me?: string): Promise<League> {
  await closeWeek(db, now);
  const week = weekOf(dayOf(now));
  const all = await standings(db, week, now);
  const withXp = all.filter((s) => s.xp_week > 0).length;
  const row = (s: Standing, i: number) => ({
    place: i + 1, id: s.id, name: s.name, level: s.level, color: s.color, utc_offset: s.utc_offset, activity: s.activity, xp_week: s.xp_week,
  });
  const out: League = {
    week,
    ends_at: new Date(endOf(week)).toISOString().replace(".000Z", "Z"),
    total: all.length,
    awake: all.filter((s) => s.activity !== "asleep").length,
    with_xp: withXp,
    rows: all.slice(0, LEAGUE_ROWS).map(row),
    today: { with_xp: 0, rows: [], crown: null },
  };
  await closeDay(db, now);
  const today = await todayStandings(db, now);
  out.today = {
    with_xp: today.filter((s) => s.xp_today > 0).length,
    rows: today.slice(0, LEAGUE_ROWS).map((s, i) => ({
      place: i + 1, id: s.id, name: s.name, level: s.level, color: s.color, utc_offset: s.utc_offset, activity: s.activity, xp_today: s.xp_today,
    })),
    crown: await crown(db, now),
  };
  if (me) {
    const t = today.findIndex((s) => s.id === me);
    if (t >= 0) {
      const mine = today[t];
      const ahead = t > 0 ? today[t - 1] : null;
      const behind = t + 1 < today.length ? today[t + 1] : null;
      out.today.me = {
        place: t + 1,
        xp_today: mine.xp_today,
        ahead: ahead && { id: ahead.id, name: ahead.name, by: ahead.xp_today - mine.xp_today },
        behind: behind && { id: behind.id, name: behind.name, by: mine.xp_today - behind.xp_today },
      };
    }
  }
  if (me) {
    const i = all.findIndex((s) => s.id === me);
    if (i >= 0) {
      const mine = all[i];
      const ahead = i > 0 ? all[i - 1] : null;
      const behind = i + 1 < all.length ? all[i + 1] : null;
      out.me = {
        place: i + 1,
        xp_week: mine.xp_week,
        top_percent: mine.xp_week > 0 && withXp ? Math.ceil(((i + 1) * 100) / withXp) : null,
        ahead: ahead && { id: ahead.id, name: ahead.name, by: ahead.xp_week - mine.xp_week },
        behind: behind && { id: behind.id, name: behind.name, by: mine.xp_week - behind.xp_week },
      };
    }
    out.last_week = await lastWeek(db, me, now);
  }
  return out;
}

export interface Profile {
  id: string;
  name: string;
  level: number;
  color: number;
  region: Region | null;
  utc_offset: number | null;
  activity: Activity;
  days_in_a_row: number;
  medals: { gold: number; silver: number; bronze: number };
  week: { xp: number; place: number };
  best_week: number;
  today: { turns: number; ships: number; tests_passed: number; xp: number; place: number };
  between?: {
    from_them: { kind: string; at: string } | null;
    from_you: { kind: string; at: string } | null;
    you_beat_them: string | null;
  };
}

/** One buddy's public profile, and with `viewer`, what's between them. Null for none. */
export async function profile(db: Db, id: string, now: number, viewer?: string): Promise<Profile | null> {
  const [b] = await db.query<{ seed: boolean; seed_strength: number | null; utc_offset: number | null; days_in_a_row: number }>(
    "select seed, seed_strength, utc_offset, days_in_a_row from buddies where id = $1",
    [id],
  );
  if (!b) return null;
  await closeWeek(db, now);
  const week = weekOf(dayOf(now));
  const all = await standings(db, week, now);
  const i = all.findIndex((s) => s.id === id);
  const s = all[i];
  const medals = await medalsOf(db, id);
  const [best] = await db.query<{ xp: number }>("select coalesce(max(xp), 0)::int as xp from league_results where buddy = $1", [id]);
  const today = dayOf(now);
  let counts = { turns: 0, ships: 0, tests_passed: 0 };
  if (b.seed) {
    const d = seedDay(id, b.seed_strength ?? 300, b.utc_offset ?? 0, today, now);
    counts = { turns: d.turns, ships: d.ships, tests_passed: d.tests_passed };
  } else {
    const [d] = await db.query<typeof counts>(
      "select turns, ships, tests_passed from buddy_days where buddy = $1 and day = $2::date",
      [id, today],
    );
    if (d) counts = d;
  }
  // A seed's days in a row: every working day since it rested last, at most two weeks.
  const daysInARow = b.seed
    ? daysFrom(addDays(today, -13), today).filter((day) => seedDay(id, b.seed_strength ?? 300, b.utc_offset ?? 0, day, endOf(weekOf(day))).xp >= 100).length
    : b.days_in_a_row;
  const todays = await todayStandings(db, now);
  const t = todays.findIndex((x) => x.id === id);
  const out: Profile = {
    id,
    name: s.name,
    level: s.level,
    color: s.color,
    region: regionOf(s.utc_offset),
    utc_offset: s.utc_offset,
    activity: s.activity,
    days_in_a_row: daysInARow,
    medals,
    week: { xp: s.xp_week, place: i + 1 },
    best_week: Math.max(best.xp, s.xp_week),
    today: { ...counts, xp: todays[t]?.xp_today ?? 0, place: t + 1 },
  };
  if (viewer && viewer !== id) {
    const last = async (from: string, to: string) => {
      const [g] = await db.query<{ kind: string; at: string }>(
        `select kind, to_char(created_at at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS"Z"') as at
           from gestures where from_buddy = $1 and to_buddy = $2 order by id desc limit 1`,
        [from, to],
      );
      return g ?? null;
    };
    const [beat] = await db.query<{ week: string }>(
      `select to_char(mine.week, 'YYYY-MM-DD') as week from league_results mine
         join league_results theirs on theirs.week = mine.week and theirs.league = mine.league and theirs.buddy = $2
        where mine.buddy = $1 and mine.place < theirs.place order by mine.week desc limit 1`,
      [viewer, id],
    );
    out.between = { from_them: await last(id, viewer), from_you: await last(viewer, id), you_beat_them: beat?.week ?? null };
  }
  return out;
}

/** Makes `n` seeds, with names from the list and strengths from 100 to 700. Returns their ids. */
export async function addSeeds(db: Db, n: number, names: readonly string[]): Promise<string[]> {
  const ids: string[] = [];
  const offsets = [-480, -420, -300, -240, -180, 0, 60, 120, 180, 330, 480, 540, 600];
  for (let i = 0; i < n; i++) {
    const id = crypto.randomUUID();
    const strength = 100 + Math.floor(Math.random() * 601);
    const name = names[i % names.length] + (i >= names.length ? ` ${Math.floor(i / names.length) + 1}` : "");
    await db.query(
      `insert into buddies (id, key_hash, name, name_ok, level, color, utc_offset, activity, seen_at, created_at, seed, seed_strength)
       values ($1, decode(md5($8), 'hex'), $2, true, $3, $4, $5, 'idle', now(), now() - make_interval(days => $6), true, $7)`,
      [id, name, 1 + Math.floor(Math.random() * 12), Math.floor(Math.random() * 8), offsets[i % offsets.length],
        Math.floor(Math.random() * 60), strength, id],
    );
    ids.push(id);
  }
  return ids;
}

/** Deletes every seed, with its days, results and medals. Returns how many. */
export async function removeSeeds(db: Db): Promise<number> {
  return (await db.query("delete from buddies where seed returning id")).length;
}
