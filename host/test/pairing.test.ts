import { beforeEach, describe, expect, test } from "bun:test";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { verifyToken } from "../src/devices";
import { PairingSession, pairReply, pairingUri } from "../src/pairing";

beforeEach(() => {
  process.env.GLASSBRIDGE_HOME = mkdtempSync(path.join(tmpdir(), "gb-pair-"));
});

function clock(start = 1_700_000_000_000) {
  let t = start;
  return { now: () => t, advance: (ms: number) => void (t += ms) };
}

function wrongCodeFor(code: string): string {
  return code === "0000000000" ? "1111111111" : "0000000000";
}

describe("PairingSession", () => {
  test("a wrong code is bad", () => {
    const s = new PairingSession();
    expect(s.attempt(wrongCodeFor(s.code))).toBe("bad");
  });

  test("the correct code is ok once, then every attempt is locked", () => {
    const s = new PairingSession();
    expect(s.attempt(s.code)).toBe("ok");
    expect(s.attempt(s.code)).toBe("locked");
  });

  test("one millisecond after five minutes the code is expired", () => {
    const c = clock();
    const s = new PairingSession({ now: c.now });
    c.advance(5 * 60_000 + 1);
    expect(s.attempt(s.code)).toBe("expired");
  });

  test("five bad attempts lock the session, even with the correct code", () => {
    const s = new PairingSession();
    const wrong = wrongCodeFor(s.code);
    for (let i = 0; i < 5; i++) expect(s.attempt(wrong)).toBe("bad");
    expect(s.attempt(s.code)).toBe("locked");
  });
});

describe("pairingUri", () => {
  test("encodes version, addresses, fingerprint and code exactly", () => {
    const fp = "a".repeat(64);
    expect(pairingUri(["192.168.1.5:47820", "100.90.1.2:47820"], fp, "ABCDEFGHJK")).toBe(
      `glassbridge://pair?v=1&a=192.168.1.5:47820,100.90.1.2:47820&fp=${fp}&c=ABCDEFGHJK`,
    );
  });
});

describe("pairReply", () => {
  test("the correct code issues a token that verifies to the new device", () => {
    const s = new PairingSession();
    const reply = pairReply(s, { code: s.code, device_name: "Ray's iPhone" });
    expect(reply.status).toBe(200);
    expect(verifyToken(reply.body.token)?.id).toBe(reply.body.device_id);
  });

  test("failures map to the documented status codes", () => {
    const bad = new PairingSession();
    expect(pairReply(bad, { code: wrongCodeFor(bad.code), device_name: "x" })).toMatchObject({
      status: 403,
      body: { error: "bad_code" },
    });

    const c = clock();
    const expired = new PairingSession({ now: c.now });
    c.advance(5 * 60_000 + 1);
    expect(pairReply(expired, { code: expired.code, device_name: "x" })).toMatchObject({
      status: 410,
      body: { error: "expired" },
    });

    const used = new PairingSession();
    pairReply(used, { code: used.code, device_name: "x" });
    expect(pairReply(used, { code: used.code, device_name: "x" })).toMatchObject({
      status: 423,
      body: { error: "locked" },
    });
  });
});
