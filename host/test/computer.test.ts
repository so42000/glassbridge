import { describe, expect, test } from "bun:test";
import { buildComputerCommand, type ComputerContext } from "../src/tools-computer";

const toolsOn =
  (...bins: string[]): ComputerContext["which"] =>
  (bin) =>
    bins.includes(bin) ? `/usr/bin/${bin}` : null;

describe("linux computer commands", () => {
  test("media play_pause uses playerctl", () => {
    const r = buildComputerCommand("linux", "media", { command: "play_pause" }, { which: toolsOn("playerctl") });
    expect(r).toEqual({ argv: ["playerctl", "play-pause"] });
  });

  test("volume_up prefers wpctl when it is installed", () => {
    const r = buildComputerCommand("linux", "media", { command: "volume_up" }, { which: toolsOn("wpctl") });
    expect(r).toEqual({ argv: ["wpctl", "set-volume", "-l", "1.0", "@DEFAULT_AUDIO_SINK@", "10%+"] });
  });

  test("volume_up falls back to pactl when wpctl is missing", () => {
    const r = buildComputerCommand("linux", "media", { command: "volume_up" }, { which: toolsOn("pactl") });
    expect(r).toEqual({ argv: ["pactl", "set-sink-volume", "@DEFAULT_SINK@", "+10%"] });
  });

  test("screenshot uses the first installed tool", () => {
    const r = buildComputerCommand("linux", "screenshot", {}, { which: toolsOn("grim"), outPath: "/tmp/shot.png" });
    expect(r).toEqual({ argv: ["grim", "/tmp/shot.png"] });
  });

  test("screenshot with no tool installed is an error", () => {
    const r = buildComputerCommand("linux", "screenshot", {}, { which: toolsOn(), outPath: "/tmp/shot.png" });
    expect(r).toEqual({
      error: "No screenshot tool found (install spectacle, gnome-screenshot, grim or scrot).",
    });
  });
});

describe("windows computer commands", () => {
  test("volume_down sends five volume-down keys through PowerShell", () => {
    const r = buildComputerCommand("win32", "media", { command: "volume_down" }, { which: toolsOn() });
    expect(r).toEqual({ argv: expect.any(Array), env: { GB_KEY: "174", GB_N: "5" } });
    if (!("argv" in r)) throw new Error(r.error);
    expect(r.argv[0]).toBe("powershell.exe");
  });

  test("open a URL through the file protocol handler", () => {
    const r = buildComputerCommand("win32", "open", { target: "https://example.com" }, { which: toolsOn() });
    expect(r).toEqual({ argv: ["rundll32.exe", "url.dll,FileProtocolHandler", "https://example.com"] });
  });

  test("open refuses a relative path", () => {
    const r = buildComputerCommand("win32", "open", { target: "relative/path" }, { which: toolsOn() });
    expect(r).toEqual({ error: expect.any(String) });
  });

  test("open refuses a javascript URL", () => {
    const r = buildComputerCommand("win32", "open", { target: "javascript:alert(1)" }, { which: toolsOn() });
    expect(r).toEqual({ error: expect.any(String) });
  });
});
