import { readFileSync } from "node:fs";
import path from "node:path";
import type { SignedDataVerifier } from "@apple/app-store-server-library";
import type { AttestationVerifier } from "../src/attest.js";
import { createPrisma, type PrismaClient } from "@moonstitch/db";
import { HERO, SIDEKICK, type CreateStoryRequest } from "@moonstitch/types";
import { buildApp } from "../src/app.js";
import { loadConfig, type Config } from "../src/config.js";
import type { ImageGenerator } from "../src/images.js";
import type { DraftStory, SafetyVerdict, StoryWriter } from "../src/story/types.js";

function loadDotEnv(): Record<string, string> {
  try {
    const raw = readFileSync(path.resolve(import.meta.dirname, "../../../.env"), "utf8");
    return Object.fromEntries(
      raw
        .split("\n")
        .map((l) => l.trim())
        .filter((l) => l && !l.startsWith("#") && l.includes("="))
        .map((l) => [l.slice(0, l.indexOf("=")), l.slice(l.indexOf("=") + 1)]),
    );
  } catch {
    return {};
  }
}

const fileEnv = loadDotEnv();
export const TEST_DB_URL =
  process.env.TEST_DATABASE_URL ??
  fileEnv.TEST_DATABASE_URL ??
  process.env.DATABASE_URL ??
  fileEnv.DATABASE_URL;

export function testConfig(overrides: Partial<Record<keyof Config, string>> = {}): Config {
  if (!TEST_DB_URL) throw new Error("Set TEST_DATABASE_URL to run tests");
  return loadConfig({
    NODE_ENV: "test",
    DATABASE_URL: TEST_DB_URL,
    IMAGE_PROVIDER: "none",
    FREE_DAILY_STORIES: "3",
    PLUS_DAILY_STORIES: "20",
    GLOBAL_DAILY_STORY_CAP: "500",
    FREE_IMAGES_PER_STORY: "1",
    ...overrides,
  });
}

export function makeDraft(req: CreateStoryRequest, pages = 5): DraftStory {
  const line =
    `${HERO} pulled the soft blanket up and looked out at the quiet sky full of tiny stars. ` +
    `The moon hummed a slow and sleepy tune while the wind rocked the tall trees gently.`;
  return {
    title: `${HERO} and the Sleepy Moon`,
    heroLook: "A small child with curly hair in blue star pajamas.",
    pages: Array.from({ length: pages }, (_, i) => ({
      text: i === 0 && req.sidekickKind ? `${line} ${SIDEKICK} curled up close.` : line,
      scene: `The child at a window under a big round moon, picture ${i + 1}.`,
    })),
  };
}

/** Scripted writer: returns queued drafts/verdicts in order, then defaults. */
export class FakeWriter implements StoryWriter {
  readonly model = "fake-model";
  drafts: DraftStory[] = [];
  verdicts: SafetyVerdict[] = [];
  writeCalls: { req: CreateStoryRequest; feedback?: string }[] = [];
  reviewCalls = 0;

  async write(req: CreateStoryRequest, feedback?: string): Promise<DraftStory> {
    this.writeCalls.push({ req, feedback });
    return this.drafts.shift() ?? makeDraft(req);
  }

  async review(): Promise<SafetyVerdict> {
    this.reviewCalls++;
    return this.verdicts.shift() ?? { safe: true, reason: "fine" };
  }
}

export class FakeImages implements ImageGenerator {
  prompts: string[] = [];
  fail = false;
  async generate(prompt: string) {
    this.prompts.push(prompt);
    if (this.fail) throw new Error("boom");
    return { mimeType: "image/jpeg", bytes: new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]) };
  }
}

let shared: PrismaClient | undefined;
export function prisma(): PrismaClient {
  shared ??= createPrisma(TEST_DB_URL!);
  return shared;
}

export async function resetDb(): Promise<void> {
  await prisma().$executeRawUnsafe(
    `TRUNCATE "Image", "StoryPage", "Story", "Device", "AttestChallenge" CASCADE`,
  );
}

export async function setup(
  opts: {
    config?: Config;
    images?: ImageGenerator | null;
    storeKit?: SignedDataVerifier[];
    appAttest?: AttestationVerifier | null;
  } = {},
) {
  const writer = new FakeWriter();
  const { app, illustrator } = await buildApp({
    config: opts.config ?? testConfig(),
    prisma: prisma(),
    writer,
    images: opts.images ?? null,
    storeKit: opts.storeKit ?? [],
    appAttest: opts.appAttest ?? null,
  });
  await app.ready();
  return { app, illustrator, writer };
}

export const validRequest: CreateStoryRequest = {
  ageYears: 5,
  pronoun: "she",
  theme: "space",
  mood: "calm",
  lengthMinutes: 3,
  interests: ["rockets", "cats"],
};
