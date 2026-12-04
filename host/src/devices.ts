import { createHash, randomBytes, timingSafeEqual } from "node:crypto";
import { chmodSync, existsSync, readFileSync, writeFileSync } from "node:fs";
import { z } from "zod";
import { ensureDir, statePath, stateDir } from "./paths";

const DeviceSchema = z.object({
  id: z.string(),
  name: z.string(),
  token_sha256: z.string(),
  paired_at: z.string(),
  last_seen: z.string().nullable(),
});

export type Device = z.infer<typeof DeviceSchema>;

const DeviceFileSchema = z.object({ devices: z.array(DeviceSchema) });

const FILE = "devices.json";

function load(): Device[] {
  const file = statePath(FILE);
  if (!existsSync(file)) return [];
  return DeviceFileSchema.parse(JSON.parse(readFileSync(file, "utf8"))).devices;
}

function save(devices: Device[]): void {
  ensureDir(stateDir());
  const file = statePath(FILE);
  writeFileSync(file, JSON.stringify({ devices }, null, 2), { mode: 0o600 });
  if (process.platform !== "win32") chmodSync(file, 0o600);
}

export function addDevice(name: string): { device: Device; token: string } {
  if (name.length === 0 || name.length > 64) throw new Error("device name must be 1-64 characters");
  const token = randomBytes(32).toString("base64url");
  const device: Device = {
    id: `dev_${randomBytes(4).toString("hex")}`,
    name,
    token_sha256: createHash("sha256").update(token).digest("hex"),
    paired_at: new Date().toISOString(),
    last_seen: null,
  };
  save([...load(), device]);
  return { device, token };
}

/** Compares against every stored hash (no early exit) so timing does not reveal which device matched. */
export function verifyToken(token: string): Device | null {
  const presented = Buffer.from(createHash("sha256").update(token).digest("hex"));
  let match: Device | null = null;
  for (const device of load()) {
    const stored = Buffer.from(device.token_sha256);
    if (stored.length === presented.length && timingSafeEqual(stored, presented)) match ??= device;
  }
  return match;
}

export function revokeDevice(id: string): boolean {
  const devices = load();
  const remaining = devices.filter((d) => d.id !== id);
  if (remaining.length === devices.length) return false;
  save(remaining);
  return true;
}

export function listDevices(): Device[] {
  return load();
}

export function touchDevice(id: string): void {
  save(load().map((d) => (d.id === id ? { ...d, last_seen: new Date().toISOString() } : d)));
}
