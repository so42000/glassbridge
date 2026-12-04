import { existsSync, mkdirSync, readFileSync } from "node:fs";
import os from "node:os";
import path from "node:path";

export type Config = { port: number; bind: string };

const DEFAULT_PORT = 47820;
const DEFAULT_BIND = "0.0.0.0";

export function stateDir(): string {
  const override = process.env.GLASSBRIDGE_HOME;
  if (override) return override;
  if (process.platform === "win32") {
    const appData = process.env.APPDATA ?? path.join(os.homedir(), "AppData", "Roaming");
    return path.join(appData, "GlassBridge");
  }
  const xdg = process.env.XDG_CONFIG_HOME || path.join(os.homedir(), ".config");
  return path.join(xdg, "glassbridge");
}

/** Pure join under the state directory. Does not touch the filesystem. */
export function statePath(...parts: string[]): string {
  return path.join(stateDir(), ...parts);
}

/** Create a directory before writing into it. Write paths only. */
export function ensureDir(dir: string): void {
  mkdirSync(dir, { recursive: true });
}

export function loadConfig(): Config {
  const file = statePath("config.json");
  const fromFile = existsSync(file)
    ? (JSON.parse(readFileSync(file, "utf8")) as Partial<Config>)
    : {};
  const envPort = process.env.GLASSBRIDGE_PORT;
  const port = envPort !== undefined ? Number(envPort) : (fromFile.port ?? DEFAULT_PORT);
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw new Error(`invalid port: ${envPort ?? fromFile.port}`);
  }
  return { port, bind: fromFile.bind ?? DEFAULT_BIND };
}
