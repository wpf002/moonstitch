import type { Config } from "./config.js";

export type PlanName = "FREE" | "PLUS";

export interface PlanLimits {
  dailyStories: number;
  /** null means every page is illustrated. */
  illustratedPages: number | null;
  maxKids: number;
  /** null means the whole library is kept. */
  libraryStories: number | null;
}

export function planLimits(plan: PlanName, config: Config): PlanLimits {
  if (plan === "PLUS") {
    return {
      dailyStories: config.PLUS_DAILY_STORIES,
      illustratedPages: null,
      maxKids: config.PLUS_MAX_KIDS,
      libraryStories: null,
    };
  }
  return {
    dailyStories: config.FREE_DAILY_STORIES,
    illustratedPages: config.FREE_IMAGES_PER_STORY,
    maxKids: config.FREE_MAX_KIDS,
    libraryStories: config.FREE_LIBRARY_STORIES,
  };
}

export const DEFAULT_TIME_ZONE = "UTC";
const MAX_TIME_ZONE_LENGTH = 64;

/** The app sends its IANA zone so "tonight's story" resets at the family's midnight, not UTC's. */
export function parseTimeZone(header: string | string[] | undefined): string {
  if (typeof header !== "string" || header.length > MAX_TIME_ZONE_LENGTH) return DEFAULT_TIME_ZONE;
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: header });
    return header;
  } catch (err) {
    if (err instanceof RangeError) return DEFAULT_TIME_ZONE;
    throw err;
  }
}

export function startOfLocalDay(now: Date, timeZone: string): Date {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    timeZoneName: "longOffset",
  }).formatToParts(now);
  const part = (type: Intl.DateTimeFormatPartTypes) =>
    parts.find((p) => p.type === type)?.value ?? "";
  const offset = /GMT([+-])(\d{2}):(\d{2})/.exec(part("timeZoneName"));
  const offsetMinutes = offset
    ? (offset[1] === "-" ? -1 : 1) * (Number(offset[2]) * 60 + Number(offset[3]))
    : 0;
  const localMidnightAsUtc = Date.UTC(
    Number(part("year")),
    Number(part("month")) - 1,
    Number(part("day")),
  );
  return new Date(localMidnightAsUtc - offsetMinutes * 60_000);
}

/** A PLUS device whose paid period has ended is treated as FREE until a renewal is verified. */
export function effectivePlan(
  device: { plan: PlanName; planExpiresAt: Date | null },
  now = new Date(),
): PlanName {
  if (device.plan !== "PLUS") return "FREE";
  return device.planExpiresAt === null || device.planExpiresAt > now ? "PLUS" : "FREE";
}
