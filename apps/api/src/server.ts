import { createPrisma } from "@moonstitch/db";
import { buildApp } from "./app.js";
import { appAttestVerifier } from "./attest.js";
import { loadConfig } from "./config.js";
import { OpenAIImageGenerator } from "./images.js";
import { AnthropicStoryWriter } from "./story/anthropic.js";
import { storeKitVerifiers } from "./subscriptions.js";

const config = loadConfig();
const prisma = createPrisma(config.DATABASE_URL);

const { app, illustrator } = await buildApp({
  config,
  prisma,
  writer: new AnthropicStoryWriter(
    config.ANTHROPIC_API_KEY,
    config.STORY_MODEL,
    config.SAFETY_MODEL,
  ),
  images:
    config.IMAGE_PROVIDER === "openai"
      ? new OpenAIImageGenerator(config.OPENAI_API_KEY, config.OPENAI_IMAGE_MODEL)
      : null,
  storeKit: storeKitVerifiers(config),
  appAttest: appAttestVerifier(config),
});

const shutdown = async (signal: string) => {
  app.log.info({ signal }, "shutting down");
  await app.close();
  await prisma.$disconnect();
  process.exit(0);
};
process.on("SIGTERM", () => void shutdown("SIGTERM"));
process.on("SIGINT", () => void shutdown("SIGINT"));

await app.listen({ port: config.PORT, host: config.HOST });
await illustrator.resumePending();
