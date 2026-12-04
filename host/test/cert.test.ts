import { afterAll, beforeAll, describe, expect, test } from "bun:test";
import { X509Certificate, createPrivateKey } from "node:crypto";
import { mkdtempSync, rmSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import tls from "node:tls";
import { fingerprintOfPem, generateCert, loadOrCreateCert } from "../src/cert";

const home = mkdtempSync(path.join(tmpdir(), "gb-cert-"));
beforeAll(() => {
  process.env.GLASSBRIDGE_HOME = home;
});
afterAll(() => rmSync(home, { recursive: true, force: true }));

describe("generateCert", () => {
  test("self-signed P-256 certificate verifies and its fingerprint matches", async () => {
    const { keyPem, certPem, fingerprint } = await generateCert();
    const x509 = new X509Certificate(certPem);
    expect(x509.verify(x509.publicKey)).toBe(true);
    expect(x509.subject).toContain("CN=GlassBridge");
    expect(x509.fingerprint256.replaceAll(":", "").toLowerCase()).toBe(fingerprint);
    expect(createPrivateKey(keyPem).asymmetricKeyDetails?.namedCurve).toBe("prime256v1");
  });

  test("is valid for more than nine years from now", async () => {
    const x509 = new X509Certificate((await generateCert()).certPem);
    const nineYearsMs = 9 * 365 * 24 * 3600 * 1000;
    expect(Date.parse(x509.validTo)).toBeGreaterThan(Date.now() + nineYearsMs);
  });

  test("a TLS server with this cert is pinnable by fingerprint", async () => {
    const { keyPem, certPem, fingerprint } = await generateCert();
    const server = Bun.serve({
      port: 0,
      hostname: "127.0.0.1",
      tls: { key: keyPem, cert: certPem },
      fetch: () => new Response("ok"),
    });
    try {
      const { promise, resolve, reject } = Promise.withResolvers<string>();
      const sock = tls.connect({ host: "127.0.0.1", port: server.port, rejectUnauthorized: false }, () => {
        resolve(sock.getPeerCertificate().fingerprint256);
        sock.end();
      });
      sock.on("error", reject);
      const seen = await promise;
      expect(seen.replaceAll(":", "").toLowerCase()).toBe(fingerprint);
    } finally {
      server.stop(true);
    }
  });
});

describe("loadOrCreateCert", () => {
  test("creates the certificate once and reuses it on the next call", async () => {
    const first = await loadOrCreateCert();
    const second = await loadOrCreateCert();
    expect(second.fingerprint).toBe(first.fingerprint);
    expect(second.certPem).toBe(first.certPem);
  });

  test("fingerprint recomputed from the stored PEM equals the returned one", async () => {
    const { fingerprint, certPem } = await loadOrCreateCert();
    expect(fingerprintOfPem(certPem)).toBe(fingerprint);
  });

  test.skipIf(process.platform === "win32")("private key file is mode 0600", async () => {
    await loadOrCreateCert();
    const mode = statSync(path.join(home, "tls", "key.pem")).mode & 0o777;
    expect(mode).toBe(0o600);
  });
});
