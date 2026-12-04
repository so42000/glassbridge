import { describe, expect, test } from "bun:test";
import { parsePhoneMessage } from "../src/protocol";

describe("parsePhoneMessage accepts each phone to host message", () => {
  test("hello", () => {
    expect(parsePhoneMessage(JSON.stringify({ type: "hello", v: 1, app_version: "1.0.0" }))).toMatchObject({
      ok: true,
      msg: { type: "hello" },
    });
  });

  test("utterance", () => {
    expect(parsePhoneMessage(JSON.stringify({ type: "utterance", id: "u1", text: "what time is it" }))).toMatchObject({
      ok: true,
      msg: { type: "utterance", id: "u1" },
    });
  });

  test("verdict", () => {
    expect(
      parsePhoneMessage(JSON.stringify({ type: "verdict", request_id: "abcde", behavior: "allow" })),
    ).toMatchObject({ ok: true, msg: { type: "verdict", request_id: "abcde" } });
  });

  test("action_result", () => {
    expect(
      parsePhoneMessage(JSON.stringify({ type: "action_result", id: "a1", status: "done", message: "ok" })),
    ).toMatchObject({ ok: true, msg: { type: "action_result", status: "done" } });
  });
});

describe("parsePhoneMessage rejects bad input", () => {
  test("unknown type", () => {
    expect(parsePhoneMessage(JSON.stringify({ type: "nope" })).ok).toBe(false);
  });

  test("utterance text of length 0 or 4001", () => {
    const at = (text: string) => parsePhoneMessage(JSON.stringify({ type: "utterance", id: "u1", text }));
    expect(at("").ok).toBe(false);
    expect(at("x".repeat(4001)).ok).toBe(false);
    expect(at("x".repeat(4000)).ok).toBe(true);
  });

  test("utterance id of length 0 or 65", () => {
    const at = (id: string) => parsePhoneMessage(JSON.stringify({ type: "utterance", id, text: "hi" }));
    expect(at("").ok).toBe(false);
    expect(at("x".repeat(65)).ok).toBe(false);
  });

  test("verdict request_id containing l, or too short", () => {
    const verdict = (request_id: string) =>
      parsePhoneMessage(JSON.stringify({ type: "verdict", request_id, behavior: "allow" }));
    expect(verdict("abcdl").ok).toBe(false);
    expect(verdict("abcd").ok).toBe(false);
  });

  test("verdict behavior other than allow or deny", () => {
    expect(parsePhoneMessage(JSON.stringify({ type: "verdict", request_id: "abcde", behavior: "maybe" })).ok).toBe(
      false,
    );
  });

  test("non-JSON input", () => {
    expect(parsePhoneMessage("{not json").ok).toBe(false);
  });
});
