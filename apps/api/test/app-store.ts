import { execFileSync } from "node:child_process";
import { sign, X509Certificate } from "node:crypto";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import {
  Environment,
  SignedDataVerifier,
  type JWSTransactionDecodedPayload,
} from "@apple/app-store-server-library";

// Apple marks its StoreKit signing certificates with these extensions; the verifier requires them.
const LEAF_MARKER_OID = "1.2.840.113635.100.6.11.1";
const INTERMEDIATE_MARKER_OID = "1.2.840.113635.100.6.2.1";
const VALID_DAYS = "2";

const EXTENSIONS = `
[intermediate]
basicConstraints = critical, CA:TRUE
${INTERMEDIATE_MARKER_OID} = ASN1:NULL
[leaf]
basicConstraints = critical, CA:FALSE
${LEAF_MARKER_OID} = ASN1:NULL
`;

export const TEST_BUNDLE_ID = "com.fotiventures.moonstitch";
const TEST_APP_APPLE_ID = 1234567890;

/**
 * A throwaway certificate chain shaped like Apple's (root, intermediate, leaf), made with
 * openssl, so tests run the library's real signature and chain checks.
 */
export class FakeAppStore {
  private constructor(
    private readonly rootDer: Buffer,
    private readonly chain: string[],
    private readonly leafKey: string,
  ) {}

  static create(): FakeAppStore {
    const dir = mkdtempSync(path.join(tmpdir(), "moonstitch-appstore-"));
    const at = (name: string) => path.join(dir, name);
    const openssl = (...args: string[]) => execFileSync("openssl", args, { stdio: "pipe" });
    try {
      writeFileSync(at("ext.cnf"), EXTENSIONS);
      for (const name of ["root", "intermediate", "leaf"]) {
        openssl("ecparam", "-name", "prime256v1", "-genkey", "-noout", "-out", at(`${name}.key`));
      }
      openssl(
        "req",
        "-x509",
        "-new",
        "-key",
        at("root.key"),
        "-subj",
        "/CN=Test Root CA",
        "-days",
        VALID_DAYS,
        "-addext",
        "basicConstraints=critical,CA:TRUE",
        "-out",
        at("root.pem"),
      );
      const issue = (name: string, issuer: string, section: string, serial: string) => {
        openssl(
          "req",
          "-new",
          "-key",
          at(`${name}.key`),
          "-subj",
          `/CN=Test ${name}`,
          "-out",
          at(`${name}.csr`),
        );
        openssl(
          "x509",
          "-req",
          "-in",
          at(`${name}.csr`),
          "-CA",
          at(`${issuer}.pem`),
          "-CAkey",
          at(`${issuer}.key`),
          "-set_serial",
          serial,
          "-days",
          VALID_DAYS,
          "-extfile",
          at("ext.cnf"),
          "-extensions",
          section,
          "-out",
          at(`${name}.pem`),
        );
      };
      issue("intermediate", "root", "intermediate", "2");
      issue("leaf", "intermediate", "leaf", "3");
      const der = (name: string) => new X509Certificate(readFileSync(at(`${name}.pem`))).raw;
      return new FakeAppStore(
        der("root"),
        ["leaf", "intermediate", "root"].map((name) => der(name).toString("base64")),
        readFileSync(at("leaf.key"), "utf8"),
      );
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  }

  verifier(environment: Environment = Environment.SANDBOX): SignedDataVerifier {
    return new SignedDataVerifier(
      [this.rootDer],
      false,
      environment,
      TEST_BUNDLE_ID,
      TEST_APP_APPLE_ID,
    );
  }

  /** A signed transaction like StoreKit's `jwsRepresentation`. */
  sign(overrides: Partial<JWSTransactionDecodedPayload> = {}): string {
    const now = Date.now();
    const payload: JWSTransactionDecodedPayload = {
      transactionId: "2000000000000001",
      originalTransactionId: "2000000000000001",
      bundleId: TEST_BUNDLE_ID,
      productId: "com.fotiventures.moonstitch.plus.monthly",
      purchaseDate: now,
      originalPurchaseDate: now,
      expiresDate: now + 30 * 24 * 60 * 60 * 1000,
      type: "Auto-Renewable Subscription",
      inAppOwnershipType: "PURCHASED",
      signedDate: now,
      environment: Environment.SANDBOX,
      ...overrides,
    };
    const encode = (value: object) => Buffer.from(JSON.stringify(value)).toString("base64url");
    const input = `${encode({ alg: "ES256", x5c: this.chain })}.${encode(payload)}`;
    const signature = sign("sha256", Buffer.from(input), {
      key: this.leafKey,
      dsaEncoding: "ieee-p1363",
    });
    return `${input}.${signature.toString("base64url")}`;
  }
}
