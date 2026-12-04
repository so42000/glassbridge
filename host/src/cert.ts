import { createHash, randomBytes } from "node:crypto";
import { chmodSync, existsSync, readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import { bitString, integer, oid, seq, set, utcTime, utf8String } from "./der";
import { ensureDir, statePath } from "./paths";

export type TlsMaterial = { keyPem: string; certPem: string; fingerprint: string };

const ECDSA_SHA256 = "1.2.840.10045.4.3.2";
const COMMON_NAME = "2.5.4.3";
const DAY_MS = 24 * 3600 * 1000;

function pem(label: string, der: Uint8Array): string {
  const b64 = Buffer.from(der).toString("base64");
  const lines = (b64.match(/.{1,64}/g) ?? []).join("\n");
  return `-----BEGIN ${label}-----\n${lines}\n-----END ${label}-----\n`;
}

export function fingerprintOfPem(certPem: string): string {
  const der = Buffer.from(certPem.replace(/-----[^-]+-----/g, "").replace(/\s+/g, ""), "base64");
  return createHash("sha256").update(der).digest("hex");
}

/** WebCrypto returns ECDSA signatures as raw r‖s; X.509 wants DER SEQUENCE{INTEGER r, INTEGER s}. */
function rawToDerSignature(raw: Uint8Array): Uint8Array {
  const half = raw.length / 2;
  return seq(integer(raw.subarray(0, half)), integer(raw.subarray(half)));
}

/** Distinguished name with a single CN attribute. */
function commonName(cn: string): Uint8Array {
  return seq(set(seq(oid(COMMON_NAME), utf8String(cn))));
}

export async function generateCert(now: Date = new Date()): Promise<TlsMaterial> {
  const keys = await crypto.subtle.generateKey({ name: "ECDSA", namedCurve: "P-256" }, true, ["sign", "verify"]);
  const spki = new Uint8Array(await crypto.subtle.exportKey("spki", keys.publicKey));
  const pkcs8 = new Uint8Array(await crypto.subtle.exportKey("pkcs8", keys.privateKey));

  // 16-byte positive serial: clear the sign bit and keep the value non-zero.
  const serial = new Uint8Array(randomBytes(16));
  serial[0] = (serial[0] & 0x7f) || 1;

  const notBefore = new Date(now.getTime() - DAY_MS);
  const notAfter = new Date(now);
  notAfter.setUTCFullYear(notAfter.getUTCFullYear() + 10);

  // X.509 v1: no version field and no extensions.
  const sigAlg = seq(oid(ECDSA_SHA256));
  const tbs = seq(
    integer(serial),
    sigAlg,
    commonName("GlassBridge"),
    seq(utcTime(notBefore), utcTime(notAfter)),
    commonName("GlassBridge"),
    spki,
  );
  const raw = new Uint8Array(
    await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, keys.privateKey, tbs),
  );
  const der = seq(tbs, sigAlg, bitString(rawToDerSignature(raw)));

  return {
    keyPem: pem("PRIVATE KEY", pkcs8),
    certPem: pem("CERTIFICATE", der),
    fingerprint: createHash("sha256").update(der).digest("hex"),
  };
}

export async function loadOrCreateCert(): Promise<TlsMaterial> {
  const keyFile = statePath("tls", "key.pem");
  const certFile = statePath("tls", "cert.pem");
  if (existsSync(keyFile) && existsSync(certFile)) {
    const keyPem = readFileSync(keyFile, "utf8");
    const certPem = readFileSync(certFile, "utf8");
    return { keyPem, certPem, fingerprint: fingerprintOfPem(certPem) };
  }
  const material = await generateCert();
  ensureDir(path.dirname(keyFile));
  writeFileSync(keyFile, material.keyPem, { mode: 0o600 });
  if (process.platform !== "win32") chmodSync(keyFile, 0o600);
  writeFileSync(certFile, material.certPem);
  return material;
}
