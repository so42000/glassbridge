import { describe, expect, test } from "bun:test";
import { Outbox } from "../src/outbox";
import { OpenRequests } from "../src/permissions";
import type { HostMessage } from "../src/protocol";

const TEN_MIN = 600_000;

function clock() {
  let t = 1_700_000_000_000;
  return { now: () => t, advance: (ms: number) => void (t += ms) };
}

function reply(id: number): HostMessage {
  return { type: "reply", id: String(id), text: `reply ${id}` };
}

describe("Outbox", () => {
  test("21 pushes drain the newest 20 in FIFO order", () => {
    const outbox = new Outbox(clock().now);
    for (let i = 1; i <= 21; i++) outbox.push(reply(i));
    const ids = outbox.drain().map((m) => (m.type === "reply" ? m.id : ""));
    expect(ids).toHaveLength(20);
    expect(ids[0]).toBe("2");
    expect(ids[19]).toBe("21");
  });

  test("an item older than 10 minutes is dropped on drain", () => {
    const c = clock();
    const outbox = new Outbox(c.now);
    outbox.push(reply(1));
    c.advance(TEN_MIN + 1);
    outbox.push(reply(2));
    const ids = outbox.drain().map((m) => (m.type === "reply" ? m.id : ""));
    expect(ids).toEqual(["2"]);
  });

  test("drain empties the box", () => {
    const outbox = new Outbox(clock().now);
    outbox.push(reply(1));
    outbox.drain();
    expect(outbox.drain()).toEqual([]);
  });
});

describe("OpenRequests", () => {
  const request = { request_id: "abcde", tool_name: "Bash", description: "list files", input_preview: "ls" };

  test("take on an unknown id is false", () => {
    expect(new OpenRequests(clock().now).take("zzzzz")).toBe(false);
  });

  test("take twice returns true then false", () => {
    const open = new OpenRequests(clock().now);
    open.add(request);
    expect(open.take("abcde")).toBe(true);
    expect(open.take("abcde")).toBe(false);
  });

  test("an entry is expired one millisecond after 10 minutes", () => {
    const c = clock();
    const open = new OpenRequests(c.now);
    open.add(request);
    c.advance(TEN_MIN + 1);
    expect(open.take("abcde")).toBe(false);
  });
});
