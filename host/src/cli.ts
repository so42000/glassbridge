import type { Server } from "bun";
import { copyFileSync, existsSync, readFileSync, writeFileSync } from "node:fs";
import os from "node:os";
import path from "node:path";
import { createInterface } from "node:readline/promises";
import { fingerprintOfPem, loadOrCreateCert } from "./cert";
import { listDevices, revokeDevice } from "./devices";
import { candidateAddresses } from "./net";
import { PairingSession, pairingUri, pairReply } from "./pairing";
import { ensureDir, loadConfig, statePath } from "./paths";
import { renderQr } from "./qr";
import {
  hasAllowRule,
  MIN_CLAUDE_VERSION,
  parseSettings,
  parseVersion,
  REPLY_RULE,
  type SettingsFile,
  type Version,
  versionAtLeast,
  withAllowRule,
} from "./setup";
import { LINUX_SCREENSHOT_TOOLS } from "./tools-computer";

const PAIR_WINDOW_MS = 5 * 60_000;
const MIN_BUN: Version = [1, 3, 0];
const YES = /^y(es)?$/i;

type Check = { ok: boolean; text: string };

function isAddrInUse(err: unknown): boolean {
  return err instanceof Error && "code" in err && err.code === "EADDRINUSE";
}

async function pair(): Promise<number> {
  const { port, bind } = loadConfig();
  const addresses = candidateAddresses(port);
  if (addresses.length === 0) {
    console.error("No LAN address found. Connect this PC to a network and retry.");
    return 1;
  }

  const tls = await loadOrCreateCert();
  const session = new PairingSession();
  const outcome = Promise.withResolvers<number>();

  let server: Server<undefined>;
  try {
    server = Bun.serve({
      port,
      hostname: bind,
      tls: { key: tls.keyPem, cert: tls.certPem },
      async fetch(req) {
        const url = new URL(req.url);
        if (req.method !== "POST" || url.pathname !== "/v1/pair") {
          return new Response("not found", { status: 404 });
        }
        const body: unknown = await req.json().catch(() => null);
        const reply = pairReply(session, body);
        if (reply.device) {
          console.log(`Paired "${reply.device.name}" (${reply.device.id})`);
          outcome.resolve(0);
        } else if (reply.status === 423) {
          console.error("Too many wrong pairing codes");
          outcome.resolve(1);
        } else if (reply.status === 410) {
          console.error("Pairing code expired");
          outcome.resolve(1);
        }
        return Response.json(reply.body, { status: reply.status });
      },
    });
  } catch (err) {
    if (!isAddrInUse(err)) throw err;
    console.error(`Port ${port} is in use (is a Claude Code session running glassbridge?). Close it and retry.`);
    return 1;
  }

  const uri = pairingUri(addresses, tls.fingerprint, session.code);
  console.log(renderQr(uri));
  console.log(uri);
  console.log("Scan with the iPhone Camera app, then tap Pair in GlassBridge.");
  console.log("Waiting up to 5 minutes...");

  const timer = setTimeout(() => {
    console.error("Timed out waiting for pairing");
    outcome.resolve(1);
  }, PAIR_WINDOW_MS);
  const code = await outcome.promise;
  clearTimeout(timer);
  server.stop();
  return code;
}

function devices(): number {
  for (const d of listDevices()) {
    console.log(`${d.id}  ${d.name}  paired ${d.paired_at}  last seen ${d.last_seen ?? "never"}`);
  }
  return 0;
}

function revoke(id: string | undefined): number {
  if (!id) {
    console.error("usage: bun run revoke <device-id>");
    return 1;
  }
  if (revokeDevice(id)) {
    console.log(`Revoked ${id}`);
    return 0;
  }
  console.error(`No device ${id}`);
  return 1;
}

function settingsPath(): string {
  return path.join(os.homedir(), ".claude", "settings.json");
}

/** A missing settings file is treated as `{}`; an unreadable one throws. */
function readSettings(file: string): SettingsFile {
  return parseSettings(existsSync(file) ? readFileSync(file, "utf8") : "{}");
}

function addReplyRule(): void {
  const file = settingsPath();
  const existed = existsSync(file);
  const result = withAllowRule(readSettings(file), REPLY_RULE);
  if (!result.added) {
    console.log(`${REPLY_RULE} is already allowed in ${file}`);
    return;
  }
  ensureDir(path.dirname(file));
  if (existed) copyFileSync(file, `${file}.bak-${Date.now()}`);
  writeFileSync(file, `${JSON.stringify(result.settings, null, 2)}\n`);
  console.log(`Added ${REPLY_RULE} to ${file}`);
}

async function register(): Promise<number> {
  const channel = path.resolve(import.meta.dir, "channel.ts");
  const addArgs = ["mcp", "add", "--scope", "user", "glassbridge", "--", process.execPath, "run", channel];
  console.log(`claude mcp add --scope user glassbridge -- "${process.execPath}" run "${channel}"`);

  const rl = createInterface({ input: process.stdin, output: process.stdout });
  let runNow: boolean;
  let allowReply: boolean;
  try {
    runNow = YES.test((await rl.question("Run this now? [y/N] ")).trim());
    allowReply = YES.test(
      (
        await rl.question(
          "Allow GlassBridge replies without a prompt each time (adds mcp__glassbridge__reply to ~/.claude/settings.json permissions.allow)? [y/N] ",
        )
      ).trim(),
    );
  } finally {
    rl.close();
  }

  if (runNow) {
    if (Bun.which("claude") === null) {
      console.error("claude is not on PATH. Install Claude Code, then run the command above.");
      return 1;
    }
    const proc = Bun.spawn(["claude", ...addArgs], { stdin: "inherit", stdout: "inherit", stderr: "inherit" });
    if ((await proc.exited) !== 0) {
      console.error("claude mcp add failed");
      return 1;
    }
  }

  if (allowReply) {
    try {
      addReplyRule();
    } catch (err) {
      console.error(`Could not update ${settingsPath()}: ${err instanceof Error ? err.message : String(err)}`);
      return 1;
    }
  }

  console.log("Start Claude Code with: claude --dangerously-load-development-channels server:glassbridge");
  return 0;
}

async function claudeVersionCheck(): Promise<Check> {
  if (Bun.which("claude") === null) return { ok: false, text: "claude is not on PATH" };
  const proc = Bun.spawn(["claude", "--version"], { stdout: "pipe", stderr: "pipe" });
  const out = await new Response(proc.stdout).text();
  await proc.exited;
  const version = parseVersion(out);
  if (version === null) return { ok: false, text: "could not read claude --version" };
  const label = version.join(".");
  if (versionAtLeast(version, MIN_CLAUDE_VERSION)) return { ok: true, text: `Claude Code ${label}` };
  return {
    ok: false,
    text: `Claude Code ${label}: upgrade Claude Code: permission relay is only scoped to opted-in channels from ${MIN_CLAUDE_VERSION.join(".")}`,
  };
}

function portCheck(port: number, bind: string): Check {
  try {
    Bun.serve({ port, hostname: bind, fetch: () => new Response("") }).stop(true);
    return { ok: true, text: `port ${port} free` };
  } catch (err) {
    if (isAddrInUse(err)) return { ok: false, text: `port ${port} in use (probably a running session)` };
    return { ok: false, text: `port ${port} check failed: ${err instanceof Error ? err.message : String(err)}` };
  }
}

function certCheck(): Check {
  const file = statePath("tls", "cert.pem");
  if (!existsSync(file)) return { ok: false, text: "no certificate yet (created on first pair or run)" };
  return { ok: true, text: `certificate fingerprint ${fingerprintOfPem(readFileSync(file, "utf8"))}` };
}

function replyRuleCheck(): Check {
  try {
    if (hasAllowRule(readSettings(settingsPath()), REPLY_RULE)) {
      return { ok: true, text: `${REPLY_RULE} allowed` };
    }
    return { ok: false, text: `${REPLY_RULE} not allowed (optional: bun run register)` };
  } catch (err) {
    return { ok: false, text: `could not read ${settingsPath()}: ${err instanceof Error ? err.message : String(err)}` };
  }
}

/** Passes when at least one of `bins` is on PATH. */
function toolCheck(label: string, bins: string[]): Check {
  const found = bins.find((bin) => Bun.which(bin) !== null);
  return found === undefined
    ? { ok: false, text: `${label} missing (need one of: ${bins.join(", ")})` }
    : { ok: true, text: `${label} (${found})` };
}

function platformChecks(): Check[] {
  if (process.platform === "win32") {
    return [toolCheck("powershell.exe", ["powershell.exe"]), toolCheck("rundll32.exe", ["rundll32.exe"])];
  }
  return [
    toolCheck("playerctl", ["playerctl"]),
    toolCheck("volume control", ["wpctl", "pactl"]),
    toolCheck("screenshot tool", LINUX_SCREENSHOT_TOOLS.map(([bin]) => bin)),
    toolCheck("loginctl", ["loginctl"]),
    toolCheck("xdg-open", ["xdg-open"]),
  ];
}

async function doctor(): Promise<number> {
  const { port, bind } = loadConfig();
  const bunVersion = parseVersion(Bun.version);
  const addresses = candidateAddresses(port);
  const checks: Check[] = [
    bunVersion !== null && versionAtLeast(bunVersion, MIN_BUN)
      ? { ok: true, text: `Bun ${Bun.version}` }
      : { ok: false, text: `Bun ${Bun.version} (need ${MIN_BUN.join(".")} or newer)` },
    await claudeVersionCheck(),
    certCheck(),
    { ok: listDevices().length > 0, text: `${listDevices().length} paired device(s)` },
    portCheck(port, bind),
    addresses.length > 0
      ? { ok: true, text: `addresses: ${addresses.join(", ")}` }
      : { ok: false, text: "no LAN address found" },
    replyRuleCheck(),
    ...platformChecks(),
  ];
  for (const check of checks) console.log(`${check.ok ? "✓" : "✗"} ${check.text}`);
  return 0;
}

export async function main(argv: string[]): Promise<number> {
  const [cmd, arg] = argv;
  switch (cmd) {
    case "pair":
      return pair();
    case "devices":
      return devices();
    case "revoke":
      return revoke(arg);
    case "register":
      return register();
    case "doctor":
      return doctor();
    default:
      console.error("usage: glassbridge <pair | devices | revoke <id> | register | doctor>");
      return 1;
  }
}

if (import.meta.main) {
  process.exitCode = await main(process.argv.slice(2));
}
