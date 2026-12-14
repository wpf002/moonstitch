import { describe, expect, it } from "vitest";
import {
  DEFAULT_TIME_ZONE,
  effectivePlan,
  parseTimeZone,
  planLimits,
  startOfLocalDay,
} from "../src/plans.js";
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

describe("effectivePlan", () => {
  const now = new Date("2026-12-13T12:00:00Z");

  it("keeps Plus until the paid period ends", () => {
    const planExpiresAt = new Date("2026-12-14T00:00:00Z");
    expect(effectivePlan({ plan: "PLUS", planExpiresAt }, now)).toBe("PLUS");
    expect(effectivePlan({ plan: "PLUS", planExpiresAt }, new Date("2026-12-15T00:00:00Z"))).toBe(
      "FREE",
    );
  });

  it("treats Plus with no expiry as comped", () => {
    expect(effectivePlan({ plan: "PLUS", planExpiresAt: null }, now)).toBe("PLUS");
  });

  it("leaves Free as Free", () => {
    expect(effectivePlan({ plan: "FREE", planExpiresAt: new Date("2030-01-01") }, now)).toBe(
      "FREE",
    );
  });
});

describe("StoreKit config", () => {
  it("treats a blank APPLE_APP_ID as unset", () => {
    expect(testConfig({ APPLE_APP_ID: "" }).APPLE_APP_ID).toBeUndefined();
  });

  it("refuses unsigned Xcode transactions in production", () => {
    expect(() =>
      testConfig({ NODE_ENV: "production", ANTHROPIC_API_KEY: "k", STOREKIT_ENVIRONMENT: "xcode" }),
    ).toThrow(/STOREKIT_ENVIRONMENT/);
    expect(() =>
      testConfig({
        NODE_ENV: "production",
        ANTHROPIC_API_KEY: "k",
        STOREKIT_ENVIRONMENT: "production",
      }),
    ).toThrow(/APPLE_APP_ID/);
  });
});
