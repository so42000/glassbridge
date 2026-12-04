import { existsSync } from "node:fs";
import path from "node:path";
import type { CallToolResult, Tool } from "@modelcontextprotocol/sdk/types.js";
import { z } from "zod";
import { ensureDir, statePath } from "./paths";
import { inputSchemaOf, toolText } from "./tool-result";

const COMMAND_TIMEOUT_MS = 10_000;

export type ComputerContext = {
  which: (bin: string) => string | null;
  outPath?: string;
};

export type CommandPlan = { argv: string[]; env?: Record<string, string> };
export type CommandOutcome = CommandPlan | { error: string };

const MediaCommand = z.enum(["play_pause", "next", "previous", "volume_up", "volume_down", "mute"]);
type MediaCommand = z.infer<typeof MediaCommand>;

export const OpenArgs = z.object({ target: z.string().min(1) });
const MediaArgs = z.object({ command: MediaCommand });
const NoArgs = z.object({});

const WINDOWS_SEND_KEYS =
  "$w=New-Object -ComObject WScript.Shell; 1..$env:GB_N | % { $w.SendKeys([char][int]$env:GB_KEY) }";

const WINDOWS_SCREENSHOT =
  "Add-Type -AssemblyName System.Windows.Forms,System.Drawing; " +
  "$b=[System.Windows.Forms.SystemInformation]::VirtualScreen; " +
  "$bmp=New-Object System.Drawing.Bitmap $b.Width,$b.Height; " +
  "$g=[System.Drawing.Graphics]::FromImage($bmp); " +
  "$g.CopyFromScreen($b.Left,$b.Top,0,0,$bmp.Size); " +
  "$bmp.Save($env:GB_OUT,[System.Drawing.Imaging.ImageFormat]::Png)";

/** Windows media keys: virtual-key code and repeat count, sent through WScript.Shell. */
const WINDOWS_KEYS: Record<MediaCommand, { key: number; n: number }> = {
  play_pause: { key: 179, n: 1 },
  next: { key: 176, n: 1 },
  previous: { key: 177, n: 1 },
  volume_up: { key: 175, n: 5 },
  volume_down: { key: 174, n: 5 },
  mute: { key: 173, n: 1 },
};

/** First installed screenshot tool, with the arguments that go before the output path. */
export const LINUX_SCREENSHOT_TOOLS: Array<[string, string[]]> = [
  ["spectacle", ["-b", "-n", "-f", "-o"]],
  ["gnome-screenshot", ["-f"]],
  ["grim", []],
  ["scrot", []],
  ["import", ["-window", "root"]],
];

function isHttpUrl(target: string): boolean {
  try {
    const protocol = new URL(target).protocol;
    return protocol === "http:" || protocol === "https:";
  } catch {
    return false;
  }
}

function openTargetError(platform: "linux" | "win32", target: string): string | null {
  if (isHttpUrl(target)) return null;
  const isAbsolute = platform === "win32" ? path.win32.isAbsolute : path.posix.isAbsolute;
  if (isAbsolute(target)) return null;
  return "target must be an http(s) URL or an absolute path that exists";
}

/** A plan whose binary is absent from PATH is reported before anything runs. */
function plan(ctx: ComputerContext, argv: string[]): CommandOutcome {
  const bin = argv[0];
  return ctx.which(bin) === null ? { error: `${bin} is not installed` } : { argv };
}

function linuxVolume(ctx: ComputerContext, wpctlStep: string, pactlStep: string): CommandOutcome {
  return ctx.which("wpctl") !== null
    ? plan(ctx, ["wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", wpctlStep])
    : plan(ctx, ["pactl", "set-sink-volume", "@DEFAULT_SINK@", pactlStep]);
}

function linuxMedia(ctx: ComputerContext, command: MediaCommand): CommandOutcome {
  switch (command) {
    case "play_pause":
      return plan(ctx, ["playerctl", "play-pause"]);
    case "next":
      return plan(ctx, ["playerctl", "next"]);
    case "previous":
      return plan(ctx, ["playerctl", "previous"]);
    case "volume_up":
      return linuxVolume(ctx, "10%+", "+10%");
    case "volume_down":
      return linuxVolume(ctx, "10%-", "-10%");
    case "mute":
      return ctx.which("wpctl") !== null
        ? plan(ctx, ["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "toggle"])
        : plan(ctx, ["pactl", "set-sink-mute", "@DEFAULT_SINK@", "toggle"]);
  }
}

function linuxScreenshot(ctx: ComputerContext): CommandOutcome {
  const out = ctx.outPath;
  if (out === undefined) return { error: "screenshot needs an output path" };
  const found = LINUX_SCREENSHOT_TOOLS.find(([bin]) => ctx.which(bin) !== null);
  if (found === undefined) {
    return { error: "No screenshot tool found (install spectacle, gnome-screenshot, grim or scrot)." };
  }
  const [bin, before] = found;
  return { argv: [bin, ...before, out] };
}

/** Pure: the command for one computer tool on one platform. Runs nothing. */
export function buildComputerCommand(
  platform: "linux" | "win32",
  tool: string,
  args: object,
  ctx: ComputerContext,
): CommandOutcome {
  if (tool === "open") {
    const parsed = OpenArgs.safeParse(args);
    if (!parsed.success) return { error: `invalid arguments: ${parsed.error.message}` };
    const target = parsed.data.target;
    const error = openTargetError(platform, target);
    if (error !== null) return { error };
    return platform === "win32"
      ? { argv: ["rundll32.exe", "url.dll,FileProtocolHandler", target] }
      : plan(ctx, ["xdg-open", target]);
  }

  if (tool === "media") {
    const parsed = MediaArgs.safeParse(args);
    if (!parsed.success) return { error: `invalid arguments: ${parsed.error.message}` };
    if (platform === "linux") return linuxMedia(ctx, parsed.data.command);
    const keys = WINDOWS_KEYS[parsed.data.command];
    return {
      argv: ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", WINDOWS_SEND_KEYS],
      env: { GB_KEY: String(keys.key), GB_N: String(keys.n) },
    };
  }

  if (tool === "screenshot") {
    const parsed = NoArgs.safeParse(args);
    if (!parsed.success) return { error: `invalid arguments: ${parsed.error.message}` };
    if (platform === "linux") return linuxScreenshot(ctx);
    if (ctx.outPath === undefined) return { error: "screenshot needs an output path" };
    return {
      argv: ["powershell.exe", "-NoProfile", "-NonInteractive", "-Command", WINDOWS_SCREENSHOT],
      env: { GB_OUT: ctx.outPath },
    };
  }

  if (tool === "lock") {
    const parsed = NoArgs.safeParse(args);
    if (!parsed.success) return { error: `invalid arguments: ${parsed.error.message}` };
    return platform === "win32"
      ? { argv: ["rundll32.exe", "user32.dll,LockWorkStation"] }
      : plan(ctx, ["loginctl", "lock-session"]);
  }

  return { error: `unknown computer tool ${tool}` };
}

const COMPUTER_TOOLS: Tool[] = [
  {
    name: "computer_open",
    description: "Open an http(s) URL or an existing absolute file path on this computer.",
    inputSchema: inputSchemaOf(OpenArgs),
  },
  {
    name: "computer_media",
    description: "Control media playback or volume on this computer.",
    inputSchema: inputSchemaOf(MediaArgs),
  },
  {
    name: "computer_screenshot",
    description: "Save a screenshot of this computer's screen. Returns the file path to read.",
    inputSchema: inputSchemaOf(NoArgs),
  },
  {
    name: "computer_lock",
    description: "Lock this computer's screen.",
    inputSchema: inputSchemaOf(NoArgs),
  },
];

export const computerTools: Tool[] = COMPUTER_TOOLS;

/** Runs one computer_* tool on this machine. Bounded by a 10 s timeout; no shell is involved. */
export async function runComputerTool(name: string, rawArgs: unknown): Promise<CallToolResult> {
  const platform = process.platform;
  if (platform !== "linux" && platform !== "win32") return toolText(`Unsupported platform ${platform}`, true);

  const tool = name.replace(/^computer_/, "");
  const args = rawArgs ?? {};

  const ctx: ComputerContext = { which: Bun.which };
  let outPath: string | undefined;
  if (tool === "screenshot") {
    ensureDir(statePath("inbox"));
    outPath = statePath("inbox", `screenshot-${Date.now()}.png`);
    ctx.outPath = outPath;
  }

  const outcome = buildComputerCommand(platform, tool, typeof args === "object" ? args : {}, ctx);
  if ("error" in outcome) return toolText(outcome.error, true);

  // A file target must exist; buildComputerCommand only checks that it is absolute.
  if (tool === "open") {
    const target = OpenArgs.parse(args).target;
    if (!isHttpUrl(target) && !existsSync(target)) {
      return toolText(`${target} does not exist`, true);
    }
  }

  const proc = Bun.spawn(outcome.argv, {
    env: { ...process.env, ...outcome.env },
    stdout: "ignore",
    stderr: "pipe",
    timeout: COMMAND_TIMEOUT_MS,
  });
  const [stderr, code] = await Promise.all([new Response(proc.stderr).text(), proc.exited]);
  if (proc.signalCode !== null) return toolText(`${outcome.argv[0]} timed out after 10 seconds.`, true);
  if (code !== 0) return toolText(stderr.trim() || `${outcome.argv[0]} exited with code ${code}`, true);
  if (outPath !== undefined) return toolText(`Saved screenshot to ${outPath}. Read that file to view it.`);
  return toolText("done");
}
