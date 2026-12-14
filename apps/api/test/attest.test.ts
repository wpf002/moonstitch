import { createHash, randomBytes } from "node:crypto";
import { afterAll, beforeEach, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import { appAttestVerifier, type AttestationVerifier } from "../src/attest.js";
import { prisma, resetDb, setup, testConfig } from "./helpers.js";

beforeEach(resetDb);
afterAll(async () => {
  await prisma().$disconnect();
});

/** Stands in for Apple's check: accepts only bytes that bind this key to this challenge. */
const fakeAppAttest: AttestationVerifier = ({ keyId, attestation, challenge }) => {
  if (Buffer.from(attestation).toString("utf8") !== `genuine:${keyId}:${challenge}`) {
    throw new Error("not genuine");
  }
};

function newKeyId(): string {
  return createHash("sha256").update(randomBytes(32)).digest("base64");
}

function attestationFor(keyId: string, challenge: string): string {
  return Buffer.from(`genuine:${keyId}:${challenge}`).toString("base64");
}

async function challenge(app: FastifyInstance): Promise<string> {
  const res = await app.inject({ method: "POST", url: "/v1/devices/challenge" });
  expect(res.statusCode).toBe(201);
  return res.json().challenge as string;
}

function registerWith(app: FastifyInstance, payload: object) {
  return app.inject({ method: "POST", url: "/v1/devices", payload });
}

describe("App Attest registration", () => {
  it("registers a device whose attestation binds its key to a fresh challenge", async () => {
    const { app } = await setup({ appAttest: fakeAppAttest });
    const keyId = newKeyId();
    const value = await challenge(app);

    const res = await registerWith(app, {
      keyId,
      challenge: value,
      attestation: attestationFor(keyId, value),
    });

    expect(res.statusCode).toBe(201);
    expect(res.json().token).toMatch(/^ms_/);
    const device = await prisma().device.findFirstOrThrow();
    expect(device.appAttestKeyId).toBe(keyId);
    expect(await prisma().attestChallenge.count()).toBe(0);
  });

  it("refuses a registration with no attestation", async () => {
    const { app } = await setup({ appAttest: fakeAppAttest });
    const res = await app.inject({ method: "POST", url: "/v1/devices" });
    expect(res.statusCode).toBe(401);
    expect(res.json().error).toBe("attestation_required");
    expect(await prisma().device.count()).toBe(0);
  });

  it("refuses an attestation that doesn't verify and burns the challenge", async () => {
    const { app } = await setup({ appAttest: fakeAppAttest });
    const keyId = newKeyId();
    const value = await challenge(app);

    const forged = await registerWith(app, {
      keyId,
      challenge: value,
      attestation: attestationFor(newKeyId(), value),
    });
    expect(forged.statusCode).toBe(401);
    expect(forged.json().error).toBe("attestation_failed");

    const retry = await registerWith(app, {
      keyId,
      challenge: value,
      attestation: attestationFor(keyId, value),
    });
    expect(retry.json().error).toBe("invalid_challenge");
    expect(await prisma().device.count()).toBe(0);
  });

  it("uses each challenge once and refuses expired or unknown ones", async () => {
    const { app } = await setup({ appAttest: fakeAppAttest });
    const value = await challenge(app);
    const first = newKeyId();
    expect(
      (
        await registerWith(app, {
          keyId: first,
          challenge: value,
          attestation: attestationFor(first, value),
        })
      ).statusCode,
    ).toBe(201);

    const second = newKeyId();
    const reused = await registerWith(app, {
      keyId: second,
      challenge: value,
      attestation: attestationFor(second, value),
    });
    expect(reused.json().error).toBe("invalid_challenge");

    await prisma().attestChallenge.create({
      data: { value: "stale", expiresAt: new Date(Date.now() - 1000) },
    });
    const stale = await registerWith(app, {
      keyId: second,
      challenge: "stale",
      attestation: attestationFor(second, "stale"),
    });
    expect(stale.json().error).toBe("invalid_challenge");
  });

  it("lets one attested key register only one device", async () => {
    const { app } = await setup({ appAttest: fakeAppAttest });
    const keyId = newKeyId();
    for (const expected of [201, 409]) {
      const value = await challenge(app);
      const res = await registerWith(app, {
        keyId,
        challenge: value,
        attestation: attestationFor(keyId, value),
      });
      expect(res.statusCode).toBe(expected);
    }
    expect(await prisma().device.count()).toBe(1);
  });

  it("rejects a malformed attestation with Apple's real verifier", async () => {
    const config = testConfig({ APP_ATTEST: "production", APPLE_TEAM_ID: "ABCDE12345" });
    const { app } = await setup({ config, appAttest: appAttestVerifier(config) });
    const keyId = newKeyId();
    const value = await challenge(app);

    const res = await registerWith(app, {
      keyId,
      challenge: value,
      attestation: Buffer.from("not an attestation").toString("base64"),
    });

    expect(res.statusCode).toBe(401);
    expect(res.json().error).toBe("attestation_failed");
  });
});

describe("App Attest config", () => {
  it("is off by default for tests and the simulator", () => {
    expect(appAttestVerifier(testConfig())).toBeNull();
  });

  it("must be on in production and needs a team ID", () => {
    const production = { NODE_ENV: "production", ANTHROPIC_API_KEY: "k" } as const;
    expect(() => testConfig({ ...production, APP_ATTEST: "off" })).toThrow(/APP_ATTEST/);
    expect(() => testConfig({ APP_ATTEST: "production" })).toThrow(/APPLE_TEAM_ID/);
  });
});
