import { z } from "zod";

/** Placeholder the model writes instead of the child's name. The app swaps it on-device. */
export const HERO = "{{HERO}}";
/** Placeholder for the child's pet or toy name. */
export const SIDEKICK = "{{SIDEKICK}}";

export const THEMES = [
  "space",
  "ocean",
  "forest",
  "dinosaurs",
  "castles",
  "farm",
  "trains",
  "weather",
  "bugs",
  "snow",
] as const;

export const MOODS = ["calm", "silly", "brave", "magical"] as const;
export const PRONOUNS = ["she", "he", "they"] as const;
export const LENGTHS = [3, 5, 10] as const;

/** Pages per story length (minutes read aloud). */
export const PAGES_FOR_LENGTH: Record<(typeof LENGTHS)[number], { min: number; max: number }> = {
  3: { min: 4, max: 6 },
  5: { min: 6, max: 8 },
  10: { min: 10, max: 14 },
};

// Interests and sidekick kinds are free text from a parent. Keep them to plain words so
// they can't carry instructions or names of real people into the prompt.
const plainWords = z
  .string()
  .trim()
  .min(2)
  .max(30)
  .regex(/^[\p{L}][\p{L} '-]*$/u, "Letters, spaces, hyphens and apostrophes only");

export const CreateStoryRequest = z
  .object({
    ageYears: z.number().int().min(2).max(10),
    pronoun: z.enum(PRONOUNS),
    theme: z.enum(THEMES),
    mood: z.enum(MOODS),
    lengthMinutes: z.union([z.literal(3), z.literal(5), z.literal(10)]),
    interests: z.array(plainWords).max(5).default([]),
    sidekickKind: plainWords.optional(),
  })
  .strict();
export type CreateStoryRequest = z.infer<typeof CreateStoryRequest>;

export const StoryPageDto = z.object({
  index: z.number().int(),
  text: z.string(),
  imageStatus: z.enum(["NONE", "PENDING", "READY", "FAILED"]),
  imageUrl: z.string().nullable(),
});
export type StoryPageDto = z.infer<typeof StoryPageDto>;

export const StoryDto = z.object({
  id: z.string().uuid(),
  title: z.string(),
  theme: z.string(),
  mood: z.string(),
  lengthMinutes: z.number().int(),
  createdAt: z.string(),
  pages: z.array(StoryPageDto),
});
export type StoryDto = z.infer<typeof StoryDto>;

export const StorySummaryDto = z.object({
  id: z.string().uuid(),
  title: z.string(),
  theme: z.string(),
  createdAt: z.string(),
  coverUrl: z.string().nullable(),
});
export type StorySummaryDto = z.infer<typeof StorySummaryDto>;

export const MeDto = z.object({
  plan: z.enum(["FREE", "PLUS"]),
  storiesToday: z.number().int(),
  dailyLimit: z.number().int(),
  maxKids: z.number().int(),
  libraryLimit: z.number().int().nullable(),
  allPagesIllustrated: z.boolean(),
});
export type MeDto = z.infer<typeof MeDto>;

export const REPORT_REASONS = ["scary", "unsafe", "not_sleepy", "other"] as const;
export const ReportStoryRequest = z.object({ reason: z.enum(REPORT_REASONS) }).strict();
export type ReportStoryRequest = z.infer<typeof ReportStoryRequest>;

export const ErrorDto = z.object({ error: z.string(), message: z.string() });
export type ErrorDto = z.infer<typeof ErrorDto>;

/** A StoreKit 2 `Transaction.jwsRepresentation`. The server verifies Apple's signature; the app never sends a plan. */
export const VerifySubscriptionRequest = z
  .object({ signedTransaction: z.string().min(1).max(12_000) })
  .strict();
export type VerifySubscriptionRequest = z.infer<typeof VerifySubscriptionRequest>;
