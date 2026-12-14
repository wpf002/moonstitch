import Fastify, { type FastifyInstance, type FastifyReply } from "fastify";
import helmet from "@fastify/helmet";
import rateLimit from "@fastify/rate-limit";
import { z, ZodError } from "zod";
import type { SignedDataVerifier } from "@apple/app-store-server-library";
import {
  Prisma,
  type Device,
  type PrismaClient,
  type Story,
  type StoryPage,
  type Image,
} from "@moonstitch/db";
import {
  CreateStoryRequest,
  ReportStoryRequest,
  VerifySubscriptionRequest,
  type MeDto,
  type StoryDto,
  type StorySummaryDto,
} from "@moonstitch/types";
import {
  CHALLENGE_TTL_MS,
  RegisterDeviceRequest,
  newChallenge,
  type AttestationVerifier,
} from "./attest.js";
import { newDeviceToken, requireDevice } from "./auth.js";
import type { Config } from "./config.js";
import { Illustrator, type ImageGenerator } from "./images.js";
import { effectivePlan, parseTimeZone, planLimits, startOfLocalDay } from "./plans.js";
import { generateStory } from "./story/generate.js";
import {
  InvalidTransactionError,
  RetryableVerificationError,
  applyPlusPeriod,
  plusPeriod,
  verifyTransaction,
} from "./subscriptions.js";
import { GenerationError, type StoryWriter } from "./story/types.js";

export interface AppDeps {
  config: Config;
  prisma: PrismaClient;
  writer: StoryWriter;
  images: ImageGenerator | null;
  storeKit: SignedDataVerifier[];
  /** Null turns App Attest off (tests and the simulator); config refuses that in production. */
  appAttest: AttestationVerifier | null;
}

type PageWithImage = StoryPage & { image: Pick<Image, "id"> | null };

const IdParam = z.object({ id: z.string().uuid() });
const REPORT_REASON = {
  scary: "SCARY",
  unsafe: "UNSAFE",
  not_sleepy: "NOT_SLEEPY",
  other: "OTHER",
} as const satisfies Record<ReportStoryRequest["reason"], string>;
const IdempotencyKey = z.string().uuid().optional();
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

  // One-time value for the app to sign into its App Attest attestation.
  app.post(
    "/v1/devices/challenge",
    { config: { rateLimit: { max: 20, timeWindow: "1 hour" } } },
    async (_req, reply) => {
      const value = newChallenge();
      await prisma.$transaction([
        prisma.attestChallenge.deleteMany({ where: { expiresAt: { lt: new Date() } } }),
        prisma.attestChallenge.create({
          data: { value, expiresAt: new Date(Date.now() + CHALLENGE_TTL_MS) },
        }),
      ]);
      return reply.code(201).send({ challenge: value });
    },
  );

  const refuseRegistration = (reply: FastifyReply, error: string, message: string) =>
    reply.code(401).send({ error, message });

  // Register an install. With App Attest on, only a genuine copy of the app on a real
  // device can do this, and each attested key registers once, so free quotas can't be farmed.
  app.post(
    "/v1/devices",
    { config: { rateLimit: { max: 10, timeWindow: "1 hour" } } },
    async (req, reply) => {
      let appAttestKeyId: string | null = null;
      if (deps.appAttest) {
        const parsed = RegisterDeviceRequest.safeParse(req.body ?? {});
        if (!parsed.success) {
          return refuseRegistration(reply, "attestation_required", "Update the app to continue");
        }
        const { keyId, attestation, challenge } = parsed.data;
        const { count } = await prisma.attestChallenge.deleteMany({
          where: { value: challenge, expiresAt: { gt: new Date() } },
        });
        if (count === 0) {
          return refuseRegistration(reply, "invalid_challenge", "Try again");
        }
        try {
          deps.appAttest({ keyId, attestation: Buffer.from(attestation, "base64"), challenge });
        } catch (err) {
          req.log.warn(
            { reason: err instanceof Error ? err.message : String(err) },
            "attestation rejected",
          );
          return refuseRegistration(
            reply,
            "attestation_failed",
            "This copy of the app couldn't be verified",
          );
        }
        appAttestKeyId = keyId;
      }

      const { token, hash } = newDeviceToken();
      try {
        await prisma.device.create({ data: { tokenHash: hash, appAttestKeyId } });
      } catch (err) {
        if (err instanceof Prisma.PrismaClientKnownRequestError && err.code === "P2002") {
          return reply
            .code(409)
            .send({ error: "key_in_use", message: "This app key is already registered" });
        }
        throw err;
      }
      return reply.code(201).send({ token });
    },
  );

  const storiesSinceLocalMidnight = (
    deviceId: string,
    timeZoneHeader: string | string[] | undefined,
  ) =>
    prisma.story.count({
      where: {
        deviceId,
        createdAt: { gte: startOfLocalDay(new Date(), parseTimeZone(timeZoneHeader)) },
      },
    });

  const limitsFor = (device: Device) => planLimits(effectivePlan(device), config);

  async function meFor(device: Device, timeZoneHeader: string | string[] | undefined) {
    const plan = effectivePlan(device);
    const limits = planLimits(plan, config);
    const storiesToday = await storiesSinceLocalMidnight(device.id, timeZoneHeader);
    return {
      plan,
      storiesToday,
      dailyLimit: limits.dailyStories,
      maxKids: limits.maxKids,
      libraryLimit: limits.libraryStories,
      allPagesIllustrated: limits.illustratedPages === null,
    } satisfies MeDto;
  }

  app.get("/v1/me", { preHandler: auth }, async (req): Promise<MeDto> =>
    meFor(req.device!, req.headers["x-time-zone"]),
  );

  app.post(
    "/v1/subscriptions/verify",
    { preHandler: auth, config: { rateLimit: { max: 30, timeWindow: "1 hour" } } },
    async (req, reply) => {
      const device = req.device!;
      const { signedTransaction } = VerifySubscriptionRequest.parse(req.body);
      let period;
      try {
        period = plusPeriod(await verifyTransaction(deps.storeKit, signedTransaction));
      } catch (err) {
        if (err instanceof InvalidTransactionError) {
          req.log.warn({ reason: err.message }, "subscription rejected");
          return reply
            .code(400)
            .send({ error: "invalid_transaction", message: "That purchase couldn't be checked" });
        }
        if (err instanceof RetryableVerificationError) {
          return reply.code(503).send({
            error: "store_unavailable",
            message: "Couldn't reach the App Store. Try again.",
          });
        }
        throw err;
      }

      if (device.appStoreOriginalTransactionId !== period.originalTransactionId) {
        const sharing = await prisma.device.count({
          where: {
            appStoreOriginalTransactionId: period.originalTransactionId,
            id: { not: device.id },
          },
        });
        if (sharing >= config.SUBSCRIPTION_MAX_DEVICES) {
          req.log.warn("subscription on too many devices");
          return reply.code(409).send({
            error: "too_many_devices",
            message: "This subscription is already on too many devices",
          });
        }
      }

      const next = applyPlusPeriod(device, period);
      const updated = await prisma.device.update({
        where: { id: device.id },
        data: {
          plan: next.plan,
          planExpiresAt: next.planExpiresAt,
          appStoreOriginalTransactionId: next.appStoreOriginalTransactionId,
        },
      });
      return meFor(updated, req.headers["x-time-zone"]);
    },
  );

  app.post(
    "/v1/stories",
    { preHandler: auth, config: { rateLimit: { max: 10, timeWindow: "1 minute" } } },
    async (req, reply) => {
      const device = req.device!;
      const body = CreateStoryRequest.parse(req.body);
      const clientRequestId = IdempotencyKey.parse(req.headers["idempotency-key"]);

      if (clientRequestId) {
        const existing = await prisma.story.findUnique({
          where: { deviceId_clientRequestId: { deviceId: device.id, clientRequestId } },
          include: { pages: { include: { image: { select: { id: true } } } } },
        });
        if (existing) return reply.code(200).send(toStoryDto(existing));
      }

      if (inFlight.has(device.id)) {
        return reply.code(409).send({ error: "busy", message: "A story is already being written" });
      }

      const limits = limitsFor(device);
      const [mine, everyone] = await Promise.all([
        storiesSinceLocalMidnight(device.id, req.headers["x-time-zone"]),
        prisma.story.count({ where: { createdAt: { gte: startOfUtcDay() } } }),
      ]);
      if (mine >= limits.dailyStories) {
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

      const imageCount = !illustrator.enabled ? 0 : (limits.illustratedPages ?? draft.pages.length);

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
          clientRequestId: clientRequestId ?? null,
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

  /** Free devices see only their newest stories; older ones stay stored for when they upgrade. */
  async function oldestKeptStory(deviceId: string, limits: { libraryStories: number | null }) {
    if (limits.libraryStories === null) return null;
    const cutoff = await prisma.story.findFirst({
      where: { deviceId, status: "READY" },
      orderBy: { createdAt: "desc" },
      skip: limits.libraryStories - 1,
      select: { createdAt: true },
    });
    return cutoff?.createdAt ?? null;
  }

  app.get(
    "/v1/stories",
    { preHandler: auth },
    async (req): Promise<{ stories: StorySummaryDto[] }> => {
      const q = ListQuery.parse(req.query);
      const device = req.device!;
      const oldestKept = await oldestKeptStory(device.id, limitsFor(device));
      const stories = await prisma.story.findMany({
        where: {
          deviceId: device.id,
          status: "READY",
          createdAt: {
            ...(q.before ? { lt: new Date(q.before) } : {}),
            ...(oldestKept ? { gte: oldestKept } : {}),
          },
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

  app.post(
    "/v1/stories/:id/report",
    { preHandler: auth, config: { rateLimit: { max: 20, timeWindow: "1 hour" } } },
    async (req, reply) => {
      const { id } = IdParam.parse(req.params);
      const { reason } = ReportStoryRequest.parse(req.body);
      const story = await prisma.story.findFirst({
        where: { id, deviceId: req.device!.id },
        select: { id: true },
      });
      if (!story) return reply.code(404).send({ error: "not_found", message: "Story not found" });
      await prisma.$transaction([
        prisma.storyReport.create({ data: { storyId: id, reason: REPORT_REASON[reason] } }),
        prisma.story.update({ where: { id }, data: { status: "REPORTED" } }),
      ]);
      req.log.warn({ storyId: id, reason }, "story reported");
      return reply.code(204).send();
    },
  );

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
