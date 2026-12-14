import { readFileSync } from "node:fs";
import path from "node:path";
import {
  Environment,
  SignedDataVerifier,
  VerificationException,
  VerificationStatus,
  type JWSTransactionDecodedPayload,
} from "@apple/app-store-server-library";
import type { Config } from "./config.js";
import type { PlanName } from "./plans.js";

export const PLUS_PRODUCT_IDS: ReadonlySet<string> = new Set([
  "com.fotiventures.moonstitch.plus.monthly",
  "com.fotiventures.moonstitch.plus.yearly",
]);

const APPLE_ROOT_CA_PATH = path.resolve(import.meta.dirname, "../certs/AppleRootCA-G3.cer");

export function storeKitVerifiers(config: Config): SignedDataVerifier[] {
  if (config.STOREKIT_ENVIRONMENT === "xcode") {
    return [new SignedDataVerifier([], false, Environment.XCODE, config.APPLE_BUNDLE_ID)];
  }
  const roots = [readFileSync(APPLE_ROOT_CA_PATH)];
  // App Review buys with sandbox accounts against the production server, so both are accepted.
  return [
    new SignedDataVerifier(
      roots,
      true,
      Environment.PRODUCTION,
      config.APPLE_BUNDLE_ID,
      config.APPLE_APP_ID,
    ),
    new SignedDataVerifier(roots, true, Environment.SANDBOX, config.APPLE_BUNDLE_ID),
  ];
}

export class InvalidTransactionError extends Error {}
export class RetryableVerificationError extends Error {}

/** Tries each environment in turn; only a wrong-environment failure moves on to the next one. */
export async function verifyTransaction(
  verifiers: SignedDataVerifier[],
  signedTransaction: string,
): Promise<JWSTransactionDecodedPayload> {
  for (const verifier of verifiers) {
    try {
      return await verifier.verifyAndDecodeTransaction(signedTransaction);
    } catch (err) {
      if (!(err instanceof VerificationException)) throw err;
      if (err.status === VerificationStatus.INVALID_ENVIRONMENT) continue;
      if (err.status === VerificationStatus.RETRYABLE_VERIFICATION_FAILURE) {
        throw new RetryableVerificationError("App Store check unavailable");
      }
      throw new InvalidTransactionError(`verification failed: ${VerificationStatus[err.status]}`);
    }
  }
  throw new InvalidTransactionError("transaction is from an unexpected environment");
}

export interface PlusPeriod {
  originalTransactionId: string;
  /** Expiry, or the refund date when Apple revoked the purchase. May already be in the past. */
  activeUntil: Date;
}

export function plusPeriod(transaction: JWSTransactionDecodedPayload): PlusPeriod {
  const { productId, originalTransactionId, expiresDate, revocationDate } = transaction;
  if (!productId || !PLUS_PRODUCT_IDS.has(productId)) {
    throw new InvalidTransactionError("not a Moonstitch Plus product");
  }
  if (!originalTransactionId || expiresDate === undefined) {
    throw new InvalidTransactionError("transaction is missing its subscription fields");
  }
  const end = revocationDate === undefined ? expiresDate : Math.min(expiresDate, revocationDate);
  return { originalTransactionId, activeUntil: new Date(end) };
}

export interface DeviceSubscription {
  plan: PlanName;
  planExpiresAt: Date | null;
  appStoreOriginalTransactionId: string | null;
}

/**
 * The device fields after applying a verified period. A comped device (PLUS with no expiry)
 * keeps its plan. An older period from a different subscription never shortens a newer one.
 */
export function applyPlusPeriod(
  device: DeviceSubscription,
  period: PlusPeriod,
): DeviceSubscription {
  const linked = { ...device, appStoreOriginalTransactionId: period.originalTransactionId };
  if (device.plan === "PLUS" && device.planExpiresAt === null) return linked;
  const sameSubscription = device.appStoreOriginalTransactionId === period.originalTransactionId;
  const extendsCurrent = device.planExpiresAt === null || period.activeUntil > device.planExpiresAt;
  if (!sameSubscription && !extendsCurrent) return device;
  return { ...linked, plan: "PLUS", planExpiresAt: period.activeUntil };
}
