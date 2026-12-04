import { describe, expect, test } from "bun:test";
import { hasAllowRule, parseSettings, parseVersion, REPLY_RULE, versionAtLeast, withAllowRule } from "../src/setup";

describe("claude version parsing", () => {
  test("reads the leading semver from claude --version output", () => {
    expect(parseVersion("2.1.332 (Claude Code)\n")).toEqual([2, 1, 332]);
    expect(parseVersion("1.4.5")).toEqual([1, 4, 5]);
  });

  test("returns null when no version is present", () => {
    expect(parseVersion("command not found")).toBeNull();
  });

  test("compares versions component by component", () => {
    expect(versionAtLeast([2, 1, 332], [2, 1, 234])).toBe(true);
    expect(versionAtLeast([2, 1, 233], [2, 1, 234])).toBe(false);
    expect(versionAtLeast([3, 0, 0], [2, 1, 234])).toBe(true);
  });
});

describe("settings allow rule", () => {
  test("adds the reply rule to an empty settings object", () => {
    const result = withAllowRule(parseSettings("{}"), REPLY_RULE);
    expect(result.added).toBe(true);
    expect(result.settings).toEqual({ permissions: { allow: [REPLY_RULE] } });
  });

  test("keeps unrelated keys and existing allow entries", () => {
    const text = JSON.stringify({ theme: "dark", permissions: { allow: ["Bash(ls)"], deny: ["Read(.env)"] } });
    const result = withAllowRule(parseSettings(text), REPLY_RULE);
    expect(result.settings).toEqual({
      theme: "dark",
      permissions: { allow: ["Bash(ls)", REPLY_RULE], deny: ["Read(.env)"] },
    });
  });

  test("is idempotent: a second add changes nothing", () => {
    const once = withAllowRule(parseSettings("{}"), REPLY_RULE).settings;
    const twice = withAllowRule(once, REPLY_RULE);
    expect(twice.added).toBe(false);
    expect(twice.settings).toEqual(once);
    expect(hasAllowRule(twice.settings, REPLY_RULE)).toBe(true);
  });

  test("rejects a malformed allow list instead of overwriting it", () => {
    expect(() => parseSettings('{"permissions":{"allow":"Bash(ls)"}}')).toThrow();
  });
});
