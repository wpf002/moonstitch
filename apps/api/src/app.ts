import Fastify, { type FastifyInstance } from "fastify";
import helmet from "@fastify/helmet";
import rateLimit from "@fastify/rate-limit";
import { z, ZodError } from "zod";
import type { PrismaClient, Story, StoryPage, Image } from "@moonstitch/db";
import {
  CreateStoryRequest,
  type MeDto,
  type StoryDto,
  type StorySummaryDto,
} from "@moonstitch/types";
import { newDeviceToken, requireDevice } from "./auth.js";
import type { Config } from "./config.js";
import { Illustrator, type ImageGenerator } from "./images.js";
import { generateStory } from "./story/generate.js";
import { GenerationError, type StoryWriter } from "./story/types.js";

export interface AppDeps {
  config: Config;
  prisma: PrismaClient;
  writer: StoryWriter;
  images: ImageGenerator | null;
}

type PageWithImage = StoryPage & { image: Pick<Image, "id"> | null };

const IdParam = z.object({ id: z.string().uuid() });
const ListQuery = z.object({
  before: z.iso.datetime().optional(),
  limit: z.coerce.number().int().min(1).max(50).default(30),
});

function startOfUtcDay(now = new Date()): Date {
  return new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()));
}

function imageUrl(page: PageWithImage): string | null {
  return page.imageStatus === "READY" && page.image ? `/v1/images/${page.image.id}` : null;
}

function toStoryDto(story: Story & { pages: PageWithImage[] }): StoryDto {
  return {
    id: story.id,
    title: story.title,
    theme: story.theme,
    mood: story.mood,
    lengthMinutes: story.lengthMinutes,
    createdAt: story.createdAt.toISOString(),
    pages: story.pages
      .sort((a, b) => a.index - b.index)
      .map((p) => ({
        index: p.index,
        text: p.text,
        imageStatus: p.imageStatus,
        imageUrl: imageUrl(p),
      })),
  };
}

export async function buildApp(
  deps: AppDeps,
): Promise<{ app: FastifyInstance; illustrator: Illustrator }> {
  const { config, prisma, writer } = deps;

  const app = Fastify({
    trustProxy: config.TRUST_PROXY,
    bodyLimit: 16 * 1024,
    logger:
      config.NODE_ENV === "test"
        ? false
        : { level: config.LOG_LEVEL, redact: ["req.headers.authorization"] },
  });

  const illustrator = new Illustrator(prisma, deps.images, app.log);
  const inFlight = new Set<string>(); // devices with a story currently being written
  const auth = requireDevice(prisma);

  await app.register(helmet);
  // Keyed by client IP (runs before auth). Daily quotas per device are enforced in the route.
  await app.register(rateLimit, { global: false });

  app.setErrorHandler((err, req, reply) => {
    if (err instanceof ZodError) {
      const message = err.issues
        .map((i) => `${i.path.join(".") || "body"}: ${i.message}`)
        .join("; ");
      return reply.code(400).send({ error: "invalid_request", message });
    }
    const status = (err as { statusCode?: number }).statusCode;
    if (status && status >= 400 && status < 500) {
      return reply.code(status).send({ error: "request_error", message: (err as Error).message });
    }
    req.log.error({ err }, "unhandled error");
    return reply.code(500).send({ error: "internal", message: "Something went wrong" });
  });

  app.get("/health", async () => {
    await prisma.$queryRaw`SELECT 1`;
    return { ok: true };
  });

  // Register an install. Rate limited per IP because tokens are free to mint.
  app.post(
    "/v1/devices",
    { config: { rateLimit: { max: 10, timeWindow: "1 hour" } } },
    async (_req, reply) => {
      const { token, hash } = newDeviceToken();
      await prisma.device.create({ data: { tokenHash: hash } });
      return reply.code(201).send({ token });
    },
  );

  const dailyLimit = (plan: "FREE" | "PLUS") =>
    plan === "PLUS" ? config.PLUS_DAILY_STORIES : config.FREE_DAILY_STORIES;

  app.get("/v1/me", { preHandler: auth }, async (req): Promise<MeDto> => {
    const device = req.device!;
    const storiesToday = await prisma.story.count({
      where: { deviceId: device.id, createdAt: { gte: startOfUtcDay() } },
    });
    return { plan: device.plan, storiesToday, dailyLimit: dailyLimit(device.plan) };
  });

  app.post(
    "/v1/stories",
    { preHandler: auth, config: { rateLimit: { max: 10, timeWindow: "1 minute" } } },
    async (req, reply) => {
      const device = req.device!;
      const body = CreateStoryRequest.parse(req.body);

      if (inFlight.has(device.id)) {
        return reply.code(409).send({ error: "busy", message: "A story is already being written" });
      }

      const since = startOfUtcDay();
      const [mine, everyone] = await Promise.all([
        prisma.story.count({ where: { deviceId: device.id, createdAt: { gte: since } } }),
        prisma.story.count({ where: { createdAt: { gte: since } } }),
      ]);
      if (mine >= dailyLimit(device.plan)) {
        return reply.code(429).send({ error: "daily_limit", message: "No more stories today" });
      }
      if (everyone >= config.GLOBAL_DAILY_STORY_CAP) {
        req.log.warn("global daily story cap reached");
        return reply
          .code(503)
          .send({ error: "capacity", message: "Story time is full tonight. Try tomorrow." });
      }

      inFlight.add(device.id);
      let draft;
      try {
        draft = await generateStory(writer, body);
      } catch (err) {
        if (err instanceof GenerationError) {
          req.log.warn({ problems: err.problems }, "story rejected");
          return reply.code(502).send({
            error: "generation_failed",
            message: "Couldn't write a story that time. Try again.",
          });
        }
        throw err;
      } finally {
        inFlight.delete(device.id);
      }

      const imageCount = !illustrator.enabled
        ? 0
        : device.plan === "PLUS"
          ? draft.pages.length
          : config.FREE_IMAGES_PER_STORY;

      const story = await prisma.story.create({
        data: {
          deviceId: device.id,
          title: draft.title.slice(0, 80),
          ageYears: body.ageYears,
          pronoun: body.pronoun,
          theme: body.theme,
          mood: body.mood,
          lengthMinutes: body.lengthMinutes,
          interests: body.interests,
          sidekickKind: body.sidekickKind ?? null,
          model: writer.model,
          pages: {
            create: draft.pages.map((p, index) => ({
              index,
              text: p.text,
              scene: `${draft.heroLook} ${p.scene}`,
              imageStatus: index < imageCount ? "PENDING" : "NONE",
            })),
          },
        },
        include: { pages: { include: { image: { select: { id: true } } } } },
      });

      illustrator.enqueue(
        story.pages
          .filter((p) => p.imageStatus === "PENDING")
          .sort((a, b) => a.index - b.index)
          .map((p) => p.id),
      );
      return reply.code(201).send(toStoryDto(story));
    },
  );

  app.get(
    "/v1/stories",
    { preHandler: auth },
    async (req): Promise<{ stories: StorySummaryDto[] }> => {
      const q = ListQuery.parse(req.query);
      const stories = await prisma.story.findMany({
        where: {
          deviceId: req.device!.id,
          status: "READY",
          ...(q.before ? { createdAt: { lt: new Date(q.before) } } : {}),
        },
        orderBy: { createdAt: "desc" },
        take: q.limit,
        include: { pages: { where: { index: 0 }, include: { image: { select: { id: true } } } } },
      });
      return {
        stories: stories.map((s) => ({
          id: s.id,
          title: s.title,
          theme: s.theme,
          createdAt: s.createdAt.toISOString(),
          coverUrl: s.pages[0] ? imageUrl(s.pages[0]) : null,
        })),
      };
    },
  );

  app.get("/v1/stories/:id", { preHandler: auth }, async (req, reply) => {
    const { id } = IdParam.parse(req.params);
    const story = await prisma.story.findFirst({
      where: { id, deviceId: req.device!.id },
      include: { pages: { include: { image: { select: { id: true } } } } },
    });
    if (!story) return reply.code(404).send({ error: "not_found", message: "Story not found" });
    return toStoryDto(story);
  });

  app.delete("/v1/stories/:id", { preHandler: auth }, async (req, reply) => {
    const { id } = IdParam.parse(req.params);
    const { count } = await prisma.story.deleteMany({ where: { id, deviceId: req.device!.id } });
    if (count === 0)
      return reply.code(404).send({ error: "not_found", message: "Story not found" });
    return reply.code(204).send();
  });

  app.get("/v1/images/:id", { preHandler: auth }, async (req, reply) => {
    const { id } = IdParam.parse(req.params);
    const image = await prisma.image.findFirst({
      where: { id, page: { story: { deviceId: req.device!.id } } },
    });
    if (!image) return reply.code(404).send({ error: "not_found", message: "Image not found" });
    return reply
      .header("content-type", image.mimeType)
      .header("cache-control", "private, max-age=31536000, immutable")
      .send(Buffer.from(image.bytes));
  });

  return { app, illustrator };
}
