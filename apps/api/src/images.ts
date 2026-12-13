import type { FastifyBaseLogger } from "fastify";
import type { PrismaClient } from "@moonstitch/db";

export interface GeneratedImage {
  mimeType: string;
  bytes: Uint8Array;
}

export interface ImageGenerator {
  generate(prompt: string): Promise<GeneratedImage>;
}

/** House style for every illustration so a story's pages look like one book. */
export const ILLUSTRATION_STYLE =
  "Soft watercolor picture-book illustration for a bedtime story. Warm lamplight palette of deep indigo, " +
  "amber and cream. Rounded, gentle shapes, cozy and calm, nothing scary. No text, letters or words anywhere in the image.";

export function illustrationPrompt(scene: string): string {
  return `${ILLUSTRATION_STYLE}\n\nScene: ${scene}`;
}

export class OpenAIImageGenerator implements ImageGenerator {
  constructor(
    private readonly apiKey: string,
    private readonly model: string,
  ) {}

  async generate(prompt: string): Promise<GeneratedImage> {
    const res = await fetch("https://api.openai.com/v1/images/generations", {
      method: "POST",
      headers: { authorization: `Bearer ${this.apiKey}`, "content-type": "application/json" },
      body: JSON.stringify({
        model: this.model,
        prompt,
        n: 1,
        size: "1024x1024",
        quality: "low",
        output_format: "jpeg",
        output_compression: 80,
      }),
      signal: AbortSignal.timeout(120_000),
    });
    if (!res.ok) {
      // Don't log the body verbatim: it can echo the prompt. Status is enough to debug.
      throw new Error(`image provider returned ${res.status}`);
    }
    const json = (await res.json()) as { data?: { b64_json?: string }[] };
    const b64 = json.data?.[0]?.b64_json;
    if (!b64) throw new Error("image provider returned no image");
    return { mimeType: "image/jpeg", bytes: Buffer.from(b64, "base64") };
  }
}

/**
 * Draws pages marked PENDING, one at a time, in this process. Stories are usable before
 * their pictures arrive; the app polls the story until pages flip to READY.
 */
export class Illustrator {
  private readonly queue: string[] = [];
  private running = false;
  private idleWaiters: (() => void)[] = [];

  constructor(
    private readonly prisma: PrismaClient,
    private readonly generator: ImageGenerator | null,
    private readonly log: FastifyBaseLogger,
  ) {}

  get enabled(): boolean {
    return this.generator !== null;
  }

  enqueue(pageIds: string[]): void {
    if (!this.generator || pageIds.length === 0) return;
    this.queue.push(...pageIds);
    void this.drain();
  }

  /** Re-queue pages left PENDING by a restart. */
  async resumePending(): Promise<void> {
    if (!this.generator) return;
    const pages = await this.prisma.storyPage.findMany({
      where: { imageStatus: "PENDING" },
      select: { id: true },
      orderBy: [{ story: { createdAt: "asc" } }, { index: "asc" }],
    });
    this.enqueue(pages.map((p) => p.id));
  }

  /** Resolves when the queue is empty. Used by tests and graceful shutdown. */
  idle(): Promise<void> {
    if (!this.running && this.queue.length === 0) return Promise.resolve();
    return new Promise((resolve) => this.idleWaiters.push(resolve));
  }

  private async drain(): Promise<void> {
    if (this.running || !this.generator) return;
    this.running = true;
    try {
      let pageId: string | undefined;
      while ((pageId = this.queue.shift())) {
        await this.drawOne(this.generator, pageId);
      }
    } finally {
      this.running = false;
      const waiters = this.idleWaiters;
      this.idleWaiters = [];
      waiters.forEach((w) => w());
    }
  }

  private async drawOne(generator: ImageGenerator, pageId: string): Promise<void> {
    const page = await this.prisma.storyPage.findUnique({ where: { id: pageId } });
    if (!page || page.imageStatus !== "PENDING") return; // deleted or already handled
    try {
      const image = await generator.generate(illustrationPrompt(page.scene));
      await this.prisma.$transaction([
        this.prisma.image.create({
          data: { pageId, mimeType: image.mimeType, bytes: Buffer.from(image.bytes) },
        }),
        this.prisma.storyPage.update({ where: { id: pageId }, data: { imageStatus: "READY" } }),
      ]);
    } catch (err) {
      this.log.warn({ pageId, err: (err as Error).message }, "illustration failed");
      // The story may have been deleted while we were drawing; updateMany won't throw.
      await this.prisma.storyPage.updateMany({
        where: { id: pageId },
        data: { imageStatus: "FAILED" },
      });
    }
  }
}
