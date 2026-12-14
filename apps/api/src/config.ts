import { z } from "zod";

const bool = z
  .enum(["true", "false", "1", "0"])
  .optional()
  .transform((v) => v === "true" || v === "1");

const Env = z
  .object({
    NODE_ENV: z.enum(["development", "test", "production"]).default("development"),
    DATABASE_URL: z.string().min(1),
    PORT: z.coerce.number().int().default(3000),
    HOST: z.string().default("0.0.0.0"),
    LOG_LEVEL: z.enum(["fatal", "error", "warn", "info", "debug", "trace"]).default("info"),
    TRUST_PROXY: bool,
    ANTHROPIC_API_KEY: z.string().default(""),
    STORY_MODEL: z.string().default("claude-sonnet-5-5"),
    SAFETY_MODEL: z.string().default("claude-haiku-5-5"),
    IMAGE_PROVIDER: z.enum(["openai", "none"]).default("none"),
    OPENAI_API_KEY: z.string().default(""),
    OPENAI_IMAGE_MODEL: z.string().default("gpt-image-2"),
    FREE_DAILY_STORIES: z.coerce.number().int().min(0).default(1),
    PLUS_DAILY_STORIES: z.coerce.number().int().min(0).default(20),
    GLOBAL_DAILY_STORY_CAP: z.coerce.number().int().min(0).default(500),
    FREE_IMAGES_PER_STORY: z.coerce.number().int().min(0).default(1),
    FREE_LIBRARY_STORIES: z.coerce.number().int().min(1).default(7),
    FREE_MAX_KIDS: z.coerce.number().int().min(1).default(1),
    PLUS_MAX_KIDS: z.coerce.number().int().min(1).default(4),
    APPLE_BUNDLE_ID: z.string().min(1).default("com.fotiventures.moonstitch"),
    APPLE_APP_ID: z.preprocess(
      (v) => (v === "" ? undefined : v),
      z.coerce.number().int().positive().optional(),
    ),
    STOREKIT_ENVIRONMENT: z.enum(["production", "xcode"]).default("xcode"),
    SUBSCRIPTION_MAX_DEVICES: z.coerce.number().int().min(1).default(10),
  })
  .superRefine((env, ctx) => {
    if (env.NODE_ENV === "production" && !env.ANTHROPIC_API_KEY) {
      ctx.addIssue({
        code: "custom",
        path: ["ANTHROPIC_API_KEY"],
        message: "required in production",
      });
    }
    if (env.NODE_ENV === "production" && env.STOREKIT_ENVIRONMENT !== "production") {
      ctx.addIssue({
        code: "custom",
        path: ["STOREKIT_ENVIRONMENT"],
        message: "must be production in production: xcode skips signature checks",
      });
    }
    if (env.STOREKIT_ENVIRONMENT === "production" && env.APPLE_APP_ID === undefined) {
      ctx.addIssue({
        code: "custom",
        path: ["APPLE_APP_ID"],
        message: "required when STOREKIT_ENVIRONMENT=production",
      });
    }
    if (env.IMAGE_PROVIDER === "openai" && !env.OPENAI_API_KEY) {
      ctx.addIssue({
        code: "custom",
        path: ["OPENAI_API_KEY"],
        message: "required when IMAGE_PROVIDER=openai",
      });
    }
  });

export type Config = z.infer<typeof Env>;

export function loadConfig(source: NodeJS.ProcessEnv = process.env): Config {
  const parsed = Env.safeParse(source);
  if (!parsed.success) {
    const lines = parsed.error.issues.map((i) => `  ${i.path.join(".")}: ${i.message}`);
    throw new Error(`Invalid environment:\n${lines.join("\n")}`);
  }
  return parsed.data;
}
