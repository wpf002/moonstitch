import { afterAll, beforeAll, beforeEach, describe, expect, it } from "vitest";
import type { FastifyInstance } from "fastify";
import { Environment } from "@apple/app-store-server-library";
import { applyPlusPeriod } from "../src/subscriptions.js";
import { FakeAppStore } from "./app-store.js";
import { prisma, resetDb, setup, testConfig } from "./helpers.js";

const DAY = 24 * 60 * 60 * 1000;
const bearer = (token: string) => ({ authorization: `Bearer ${token}` });

let store: FakeAppStore;
beforeAll(() => {
  store = FakeAppStore.create();
});
beforeEach(resetDb);
afterAll(async () => {
  await prisma().$disconnect();
});

async function deviceApp(maxDevices = "10") {
  const { app } = await setup({
    storeKit: [store.verifier()],
    config: testConfig({ SUBSCRIPTION_MAX_DEVICES: maxDevices }),
  });
  return app;
}

async function register(app: FastifyInstance): Promise<string> {
  const res = await app.inject({ method: "POST", url: "/v1/devices" });
  return res.json().token as string;
}

function verify(app: FastifyInstance, token: string, signedTransaction: string) {
  return app.inject({
    method: "POST",
    url: "/v1/subscriptions/verify",
    headers: bearer(token),
    payload: { signedTransaction },
  });
}

describe("POST /v1/subscriptions/verify", () => {
  it("turns on Plus from a signed transaction and stores its expiry", async () => {
    const app = await deviceApp();
    const token = await register(app);
    const expiresDate = Date.now() + 7 * DAY;

    const res = await verify(app, token, store.sign({ expiresDate }));

    expect(res.statusCode).toBe(200);
    expect(res.json()).toMatchObject({ plan: "PLUS", dailyLimit: 20, maxKids: 4 });
    const device = await prisma().device.findFirstOrThrow();
    expect(device.plan).toBe("PLUS");
    expect(device.planExpiresAt?.getTime()).toBe(expiresDate);
    expect(device.appStoreOriginalTransactionId).toBe("2000000000000001");
  });

  it("accepts a Family Sharing transaction", async () => {
    const app = await deviceApp();
    const token = await register(app);
    const res = await verify(app, token, store.sign({ inAppOwnershipType: "FAMILY_SHARED" }));
    expect(res.json().plan).toBe("PLUS");
  });

  it("ignores any plan the client sends", async () => {
    const app = await deviceApp();
    const token = await register(app);
    const res = await app.inject({
      method: "POST",
      url: "/v1/subscriptions/verify",
      headers: bearer(token),
      payload: { signedTransaction: store.sign(), plan: "PLUS" },
    });
    expect(res.statusCode).toBe(400);
    expect((await prisma().device.findFirstOrThrow()).plan).toBe("FREE");
  });

  it("rejects a forged signature, another app and another product", async () => {
    const app = await deviceApp();
    const token = await register(app);
    const other = FakeAppStore.create();
    const genuine = store.sign();
    const tampered = genuine.slice(0, genuine.lastIndexOf(".")) + "." + other.sign().split(".")[2];

    for (const signedTransaction of [
      other.sign(),
      tampered,
      store.sign({ bundleId: "com.example.other" }),
      store.sign({ productId: "com.fotiventures.moonstitch.coins" }),
      "not-a-jws",
    ]) {
      const res = await verify(app, token, signedTransaction);
      expect(res.statusCode).toBe(400);
      expect(res.json().error).toBe("invalid_transaction");
    }
    expect((await prisma().device.findFirstOrThrow()).plan).toBe("FREE");
  });

  it("falls back to the sandbox verifier for App Review purchases", async () => {
    const { app } = await setup({
      storeKit: [store.verifier(Environment.PRODUCTION), store.verifier(Environment.SANDBOX)],
    });
    const token = await register(app);
    expect((await verify(app, token, store.sign())).json().plan).toBe("PLUS");
  });

  it("drops a refunded subscription back to Free", async () => {
    const app = await deviceApp();
    const token = await register(app);
    await verify(app, token, store.sign());

    const res = await verify(app, token, store.sign({ revocationDate: Date.now() - 1000 }));

    expect(res.json()).toMatchObject({ plan: "FREE", dailyLimit: 3, maxKids: 1 });
  });

  it("treats an expired subscription as Free", async () => {
    const app = await deviceApp();
    const token = await register(app);
    const res = await verify(app, token, store.sign({ expiresDate: Date.now() - DAY }));
    expect(res.json().plan).toBe("FREE");
    const me = await app.inject({ method: "GET", url: "/v1/me", headers: bearer(token) });
    expect(me.json().plan).toBe("FREE");
  });

  it("limits how many devices one subscription unlocks", async () => {
    const app = await deviceApp("2");
    const tokens = [await register(app), await register(app), await register(app)];
    const signed = store.sign();

    expect((await verify(app, tokens[0]!, signed)).statusCode).toBe(200);
    expect((await verify(app, tokens[1]!, signed)).statusCode).toBe(200);
    const third = await verify(app, tokens[2]!, signed);
    expect(third.statusCode).toBe(409);
    expect(third.json().error).toBe("too_many_devices");
    // A device already on the subscription can still renew.
    expect((await verify(app, tokens[0]!, signed)).statusCode).toBe(200);
  });

  it("requires a device token", async () => {
    const app = await deviceApp();
    const res = await app.inject({
      method: "POST",
      url: "/v1/subscriptions/verify",
      payload: { signedTransaction: store.sign() },
    });
    expect(res.statusCode).toBe(401);
  });
});

describe("applyPlusPeriod", () => {
  const free = { plan: "FREE" as const, planExpiresAt: null, appStoreOriginalTransactionId: null };
  const later = new Date("2027-02-01T00:00:00Z");
  const sooner = new Date("2027-01-01T00:00:00Z");

  it("keeps a comped device on Plus with no expiry", () => {
    const comped = { ...free, plan: "PLUS" as const };
    expect(applyPlusPeriod(comped, { originalTransactionId: "a", activeUntil: sooner })).toEqual({
      plan: "PLUS",
      planExpiresAt: null,
      appStoreOriginalTransactionId: "a",
    });
  });

  it("never lets another subscription's earlier end shorten the current one", () => {
    const current = {
      plan: "PLUS" as const,
      planExpiresAt: later,
      appStoreOriginalTransactionId: "a",
    };
    expect(applyPlusPeriod(current, { originalTransactionId: "b", activeUntil: sooner })).toBe(
      current,
    );
  });

  it("lets the same subscription end early after a refund", () => {
    const current = {
      plan: "PLUS" as const,
      planExpiresAt: later,
      appStoreOriginalTransactionId: "a",
    };
    expect(
      applyPlusPeriod(current, { originalTransactionId: "a", activeUntil: sooner }).planExpiresAt,
    ).toEqual(sooner);
  });
});
