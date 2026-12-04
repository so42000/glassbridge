import { z } from "zod";

/** Permission rule that lets the phone's reply tool run without a prompt each time. */
export const REPLY_RULE = "mcp__glassbridge__reply";

/** Minimum Claude Code version that supports opted-in channel permission relay. */
export const MIN_CLAUDE_VERSION: [number, number, number] = [2, 1, 234];

export type Version = [number, number, number];

/** Parses the leading `major.minor.patch` of a version string such as `claude --version` output. */
export function parseVersion(text: string): Version | null {
  const match = /^\s*(\d+)\.(\d+)\.(\d+)/.exec(text);
  if (match === null) return null;
  return [Number(match[1]), Number(match[2]), Number(match[3])];
}

export function versionAtLeast(actual: Version, minimum: Version): boolean {
  for (let i = 0; i < 3; i++) {
    if (actual[i] !== minimum[i]) return actual[i] > minimum[i];
  }
  return true;
}

/** Only the parts GlassBridge reads or writes are validated; every other key is preserved. */
const SettingsFile = z.looseObject({
  permissions: z.looseObject({ allow: z.array(z.string()).optional() }).optional(),
});
export type SettingsFile = z.infer<typeof SettingsFile>;

export function parseSettings(text: string): SettingsFile {
  return SettingsFile.parse(JSON.parse(text));
}

export function hasAllowRule(settings: SettingsFile, rule: string): boolean {
  return settings.permissions?.allow?.includes(rule) ?? false;
}

export function withAllowRule(settings: SettingsFile, rule: string): { settings: SettingsFile; added: boolean } {
  if (hasAllowRule(settings, rule)) return { settings, added: false };
  const allow = [...(settings.permissions?.allow ?? []), rule];
  return { settings: { ...settings, permissions: { ...settings.permissions, allow } }, added: true };
}
