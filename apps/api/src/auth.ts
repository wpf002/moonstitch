import { createHash, randomBytes } from "node:crypto";
import type { FastifyReply, FastifyRequest } from "fastify";
import type { Device, PrismaClient } from "@moonstitch/db";

const TOKEN_PREFIX = "ms_";

export function newDeviceToken(): { token: string; hash: string } {
  const token = TOKEN_PREFIX + randomBytes(32).toString("base64url");
  return { token, hash: hashToken(token) };
}

export function hashToken(token: string): string {
  return createHash("sha256").update(token, "utf8").digest("hex");
}

declare module "fastify" {
  interface FastifyRequest {
    device?: Device;
  }
}

/** preHandler that resolves `Authorization: Bearer ms_...` to a Device or replies 401. */
export function requireDevice(prisma: PrismaClient) {
  return async (req: FastifyRequest, reply: FastifyReply) => {
    const header = req.headers.authorization ?? "";
    const match = /^Bearer (ms_[A-Za-z0-9_-]{43})$/.exec(header);
    if (!match?.[1]) {
      return reply.code(401).send({ error: "unauthorized", message: "Missing or malformed token" });
    }
    const device = await prisma.device.findUnique({ where: { tokenHash: hashToken(match[1]) } });
    if (!device) {
      return reply.code(401).send({ error: "unauthorized", message: "Unknown token" });
    }
    req.device = device;
    // Touch lastSeenAt at most once an hour to avoid a write per request.
    if (Date.now() - device.lastSeenAt.getTime() > 60 * 60 * 1000) {
      await prisma.device.update({ where: { id: device.id }, data: { lastSeenAt: new Date() } });
    }
  };
}
