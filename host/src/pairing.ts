import { randomBytes, timingSafeEqual } from "node:crypto";
import { z } from "zod";
import { addDevice, type Device } from "./devices";

const CODE_ALPHABET = "0123456789ABCDEFGHJKMNPQRSTVWXYZ";
const CODE_LENGTH = 10;
const DEFAULT_TTL_MS = 5 * 60_000;
const DEFAULT_MAX_FAILURES = 5;

export type PairAttempt = "ok" | "bad" | "expired" | "locked";

function randomCode(): string {
  // 256 is a multiple of 32, so masking the low 5 bits is unbiased.
  return Array.from(randomBytes(CODE_LENGTH), (b) => CODE_ALPHABET[b & 31]).join("");
}

export class PairingSession {
  readonly code: string;
  readonly #now: () => number;
  readonly #expiresAt: number;
  readonly #maxFailures: number;
  #failures = 0;
  #used = false;

  constructor(o: { now?: () => number; ttlMs?: number; maxFailures?: number } = {}) {
    this.#now = o.now ?? Date.now;
    this.#expiresAt = this.#now() + (o.ttlMs ?? DEFAULT_TTL_MS);
    this.#maxFailures = o.maxFailures ?? DEFAULT_MAX_FAILURES;
    this.code = randomCode();
  }

  /** True once the code was used or too many wrong codes were entered. */
  get locked(): boolean {
    return this.#used || this.#failures >= this.#maxFailures;
  }

  attempt(code: string): PairAttempt {
    if (this.locked) return "locked";
    if (this.#now() > this.#expiresAt) return "expired";
    const given = Buffer.from(code.toUpperCase());
    const expected = Buffer.from(this.code);
    if (given.length === expected.length && timingSafeEqual(given, expected)) {
      this.#used = true;
      return "ok";
    }
    this.#failures++;
    return "bad";
  }
}

export function pairingUri(addresses: string[], fp: string, code: string): string {
  return `glassbridge://pair?v=1&a=${addresses.join(",")}&fp=${fp}&c=${code}`;
}

const PairBody = z.object({
  code: z.string(),
  device_name: z.string().min(1).max(64),
});

export type PairReply = { status: number; body: Record<string, string>; device?: Device };

/** Maps one `POST /v1/pair` body to its documented response. */
export function pairReply(session: PairingSession, body: unknown): PairReply {
  const parsed = PairBody.safeParse(body);
  if (!parsed.success) return { status: 400, body: { error: "bad_request" } };
  switch (session.attempt(parsed.data.code)) {
    case "ok": {
      const { device, token } = addDevice(parsed.data.device_name);
      return { status: 200, body: { device_id: device.id, token }, device };
    }
    case "bad":
      return { status: 403, body: { error: "bad_code" } };
    case "expired":
      return { status: 410, body: { error: "expired" } };
    case "locked":
      return { status: 423, body: { error: "locked" } };
  }
}
