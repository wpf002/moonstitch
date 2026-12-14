import { randomBytes } from "node:crypto";
import { verifyAttestation } from "node-app-attest";
import { z } from "zod";
import type { Config } from "./config.js";

export const CHALLENGE_TTL_MS = 5 * 60 * 1000;
const CHALLENGE_BYTES = 32;

/** Checks an attestation from `DCAppAttestService.attestKey`; throws when it isn't genuine. */
export type AttestationVerifier = (attestation: {
  keyId: string;
  attestation: Uint8Array;
  challenge: string;
}) => void;

const base64 = /^[A-Za-z0-9+/]+={0,2}$/;

export const RegisterDeviceRequest = z
  .object({
    // SHA-256 of the key, base64: always 44 characters.
    keyId: z.string().length(44).regex(base64),
    attestation: z.string().min(1).max(12_000).regex(base64),
    challenge: z.string().max(64),
  })
  .strict();

export function newChallenge(): string {
  return randomBytes(CHALLENGE_BYTES).toString("base64url");
}

/** Null when App Attest is off: registration is open, for tests and the simulator. */
export function appAttestVerifier(config: Config): AttestationVerifier | null {
  if (config.APP_ATTEST === "off") return null;
  const teamIdentifier = config.APPLE_TEAM_ID;
  if (!teamIdentifier) throw new Error("APPLE_TEAM_ID is required when App Attest is on");
  return ({ keyId, attestation, challenge }) => {
    verifyAttestation({
      attestation,
      challenge,
      keyId,
      bundleIdentifier: config.APPLE_BUNDLE_ID,
      teamIdentifier,
      allowDevelopmentEnvironment: config.APP_ATTEST === "development",
    });
  };
}
