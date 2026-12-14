import { describe, expect, it } from "vitest";
import { DEFAULT_TIME_ZONE, parseTimeZone, planLimits, startOfLocalDay } from "../src/plans.js";
import { testConfig } from "./helpers.js";

describe("startOfLocalDay", () => {
  it("returns the UTC instant of midnight in the given zone", () => {
    const evening = new Date("2026-12-13T03:30:00Z");
    expect(startOfLocalDay(evening, "America/New_York").toISOString()).toBe(
      "2026-12-12T05:00:00.000Z",
    );
    expect(startOfLocalDay(evening, "Asia/Kolkata").toISOString()).toBe("2026-12-12T18:30:00.000Z");
    expect(startOfLocalDay(evening, "UTC").toISOString()).toBe("2026-12-13T00:00:00.000Z");
  });

  it("follows daylight saving time", () => {
    const july = new Date("2026-07-04T02:00:00Z");
    expect(startOfLocalDay(july, "America/Los_Angeles").toISOString()).toBe(
      "2026-07-03T07:00:00.000Z",
    );
  });
});

describe("parseTimeZone", () => {
  it("accepts IANA zones and falls back to UTC for anything else", () => {
    expect(parseTimeZone("Europe/London")).toBe("Europe/London");
    expect(parseTimeZone("Not/AZone")).toBe(DEFAULT_TIME_ZONE);
    expect(parseTimeZone(undefined)).toBe(DEFAULT_TIME_ZONE);
    expect(parseTimeZone(["Europe/London", "UTC"])).toBe(DEFAULT_TIME_ZONE);
    expect(parseTimeZone("x".repeat(100))).toBe(DEFAULT_TIME_ZONE);
  });
});

describe("planLimits", () => {
  it("gives Plus every page and the whole library", () => {
    const config = testConfig();
    expect(planLimits("FREE", config)).toEqual({
      dailyStories: 3,
      illustratedPages: 1,
      maxKids: 1,
      libraryStories: 7,
    });
    expect(planLimits("PLUS", config)).toEqual({
      dailyStories: 20,
      illustratedPages: null,
      maxKids: 4,
      libraryStories: null,
    });
  });
});
