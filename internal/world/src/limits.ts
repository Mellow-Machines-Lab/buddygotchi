// Every cap and rate limit the server holds, in one place. The Mac's numbers
// can be faked, so the server never trusts more than these.

/**
 * A buddy's XP in one day: the ring is 100, and XP counts past it to this.
 * The Mac's own limit (Growth.dayMost): closeness doubles work's XP at most.
 */
export const XP_PER_DAY = 1_000;

/** The shortest time between two sends of a buddy's state: it sends on change. */
export const SEND_EVERY_MS = 10_000;

/** New buddies from one IP address in an hour. */
export const JOINS_PER_IP_PER_HOUR = 5;

/** The most each count can grow in a minute; past it a send is clamped. */
export const ADDED_PER_MINUTE = {
  turns: 20,
  tests_passed: 50,
  ships: 5,
  lines_changed: 20_000,
} as const;

/** A send covers at most this many minutes since the last, for the caps above. */
export const ADDED_MAX_MINUTES = 60;

/**
 * A buddy not seen for this long counts as asleep in the world. It sends on
 * change, and at least about every 10 minutes, so this leaves room for one
 * late heartbeat.
 */
export const AWAKE_WITHIN_MS = 15 * 60_000;

/** The snapshot's sample of buddies, the awake first. */
export const SNAPSHOT_BUDDIES = 500;

/** How long Vercel's edge keeps the snapshot. */
export const SNAPSHOT_CACHE_SECONDS = 30;

/** Gestures one buddy sends: in an hour, and to the same buddy in an hour. */
export const GESTURES_SENT_PER_HOUR = 20;
export const GESTURES_TO_ONE_PER_HOUR = 3;

/** Gestures handed out by one GET. The rest wait for the next. */
export const GESTURES_PER_READ = 100;

/** Reports that hide a name. */
export const REPORTS_TO_HIDE = 3;

/** Expiry, run by the daily cron. */
export const BUDDY_EXPIRES_DAYS = 30;
export const DAYS_KEPT = 400;
export const GESTURE_DELIVERED_KEPT_DAYS = 1;
export const GESTURE_UNREAD_KEPT_DAYS = 2;

/** Bounds on what a buddy says about itself. */
export const LEVEL_MAX = 1_000_000;
export const REWARD_DAYS_MAX = 30;

/** The league's list: the top this many, the Mac's own row besides. */
export const LEAGUE_ROWS = 100;
/** Closed weeks' places are kept this long; medals for ever. */
export const RESULTS_KEPT_WEEKS = 12;
/** What a buddy says of its days in a row, at most. */
export const DAYS_IN_A_ROW_MAX = 100_000;
/** The buddy colours: 0 is the blue of today. */
export const COLORS = 8;

/** A buddy's own days are kept this long, for the crown; crowns this long. */
export const OWN_DAYS_KEPT = 7;
export const CROWNS_KEPT_DAYS = 60;
/** A send's day counts for the Today board only this close to the server's UTC day. */
export const OWN_DAY_WITHIN_DAYS = 2;
