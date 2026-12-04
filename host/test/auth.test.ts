import { beforeEach, describe, expect, test } from "bun:test";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { addDevice, listDevices, revokeDevice, verifyToken } from "../src/devices";
import { AuthLimiter } from "../src/ratelimit";

beforeEach(() => {
  process.env.GLASSBRIDGE_HOME = mkdtempSync(path.join(tmpdir(), "gb-auth-"));
});

describe("device tokens", () => {
  test("a token verifies to the device it was issued to", () => {
    const { device, token } = addDevice("Ray's iPhone");
    expect(verifyToken(token)?.id).toBe(device.id);
  });

  test("a wrong token is rejected", () => {
    addDevice("Ray's iPhone");
    expect(verifyToken("not-a-real-token")).toBeNull();
  });

  test("devices.json stores the hash, never the raw token", () => {
    const { token } = addDevice("Ray's iPhone");
    const onDisk = readFileSync(path.join(process.env.GLASSBRIDGE_HOME!, "devices.json"), "utf8");
    expect(onDisk).not.toContain(token);
  });

  test("a revoked device no longer verifies", () => {
    const { device, token } = addDevice("Ray's iPhone");
    expect(revokeDevice(device.id)).toBe(true);
    expect(verifyToken(token)).toBeNull();
    expect(listDevices()).toHaveLength(0);
  });
});

describe("AuthLimiter", () => {
  test("five failures within 59 s block that IP until 301 s, other IPs stay allowed", () => {
    let now = 0;
    const limiter = new AuthLimiter(() => now);
    for (let i = 0; i < 5; i++) {
      now = i * 14_000;
      limiter.fail("1.2.3.4");
    }
    now = 56_000;
    expect(limiter.allowed("1.2.3.4")).toBe(false);
    expect(limiter.allowed("5.6.7.8")).toBe(true);
    now = 301_000;
    expect(limiter.allowed("1.2.3.4")).toBe(true);
  });
});
