import { afterAll, beforeAll, describe, expect, test } from "bun:test";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { Client } from "@modelcontextprotocol/sdk/client/index.js";
import { StdioClientTransport } from "@modelcontextprotocol/sdk/client/stdio.js";
import { z } from "zod";
import { BunWebSocket } from "../src/ws";
import { addDevice } from "../src/devices";

const home = mkdtempSync(join(tmpdir(), "gb-e2e-"));
process.env.GLASSBRIDGE_HOME = home;

/** Records every item pushed; `until` resolves as soon as a matching item exists, so tests never sleep. */
class Mailbox<T> {
  readonly items: T[] = [];
  #waiters: Array<() => void> = [];

  push(item: T): void {
    this.items.push(item);
    const waiters = this.#waiters;
    this.#waiters = [];
    for (const wake of waiters) wake();
  }

  async until(match: (item: T) => boolean): Promise<T> {
    for (;;) {
      const hit = this.items.find(match);
      if (hit !== undefined) return hit;
      const changed = Promise.withResolvers<void>();
      this.#waiters.push(() => changed.resolve());
      await changed.promise;
    }
  }
}

const ChannelNote = z.object({
  method: z.literal("notifications/claude/channel"),
  params: z.object({ content: z.string(), meta: z.record(z.string(), z.string()) }),
});
const PermissionNote = z.object({
  method: z.literal("notifications/claude/channel/permission"),
  params: z.object({ request_id: z.string(), behavior: z.string() }),
});
const TextResult = z.object({ content: z.array(z.object({ type: z.literal("text"), text: z.string() })) });

type Msg = Record<string, unknown> & { type: string };

const channelNotes = new Mailbox<z.infer<typeof ChannelNote>["params"]>();
const permissionDecisions = new Mailbox<z.infer<typeof PermissionNote>["params"]>();

let port = 0;
let token = "";
let client: Client;

function freePort(): number {
  const probe = Bun.listen({ hostname: "127.0.0.1", port: 0, socket: { data() {} } });
  const p = probe.port;
  probe.stop(true);
  return p;
}

function url(): string {
  return `https://127.0.0.1:${port}/v1/ws`;
}

type Phone = { ws: WebSocket; inbox: Mailbox<Msg>; closed: Promise<{ code: number; reason: string }> };

async function openPhone(auth: string | null = `Bearer ${token}`): Promise<Phone> {
  const headers: Record<string, string> = auth ? { Authorization: auth } : {};
  const ws = new BunWebSocket(url(), { headers, tls: { rejectUnauthorized: false } });
  const inbox = new Mailbox<Msg>();
  const opened = Promise.withResolvers<void>();
  const closed = Promise.withResolvers<{ code: number; reason: string }>();
  ws.onopen = () => opened.resolve();
  ws.onmessage = (e) => inbox.push(JSON.parse(String(e.data)));
  ws.onclose = (e) => closed.resolve({ code: e.code, reason: e.reason });
  await opened.promise;
  return { ws, inbox, closed: closed.promise };
}

async function helloPhone(): Promise<Phone> {
  const phone = await openPhone();
  phone.ws.send(JSON.stringify({ type: "hello", v: 1, app_version: "test" }));
  await phone.inbox.until((m) => m.type === "welcome");
  return phone;
}

async function textOf(result: unknown): Promise<string> {
  return TextResult.parse(result).content[0].text;
}

beforeAll(async () => {
  token = addDevice("test phone").token;
  port = freePort();

  client = new Client({ name: "e2e", version: "0.0.0" });
  client.setNotificationHandler(ChannelNote, (n) => channelNotes.push(n.params));
  client.setNotificationHandler(PermissionNote, (n) => permissionDecisions.push(n.params));
  await client.connect(
    new StdioClientTransport({
      command: process.execPath,
      args: [resolve(import.meta.dir, "../src/channel.ts")],
      env: { ...process.env, GLASSBRIDGE_HOME: home, GLASSBRIDGE_PORT: String(port) } as Record<string, string>,
    }),
  );

  // Readiness: retry the connection until the server answers. Each attempt awaits the socket result.
  for (;;) {
    const up = await fetch(url(), { tls: { rejectUnauthorized: false } }).then(
      (r) => r.status === 401,
      () => false,
    );
    if (up) break;
  }
});

afterAll(async () => {
  await client?.close();
  rmSync(home, { recursive: true, force: true });
});

describe("GlassBridge channel end to end", () => {
  test("(a) a WebSocket without a token is rejected with 401", async () => {
    const res = await fetch(url(), { tls: { rejectUnauthorized: false } });
    expect(res.status).toBe(401);
  });

  test("(b) hello gets welcome with v 1", async () => {
    const phone = await helloPhone();
    const welcome = phone.inbox.items.find((m) => m.type === "welcome");
    expect(welcome?.v).toBe(1);
    phone.ws.close(1000);
  });

  test("(c) an utterance becomes a channel notification and is acked", async () => {
    const phone = await helloPhone();
    phone.ws.send(JSON.stringify({ type: "utterance", id: "u1", text: "hello claude" }));

    const note = await channelNotes.until((n) => n.content === "hello claude");
    expect(note.meta).toEqual({ chat_id: "glasses", message_id: "u1", device: "test_phone" });
    await phone.inbox.until((m) => m.type === "ack" && m.id === "u1");
    phone.ws.close(1000);
  });

  test("(d) the reply tool forwards to the phone and reports sent", async () => {
    const phone = await helloPhone();

    const result = await client.callTool({ name: "reply", arguments: { text: "hi" } });
    expect(await textOf(result)).toBe("sent");
    await phone.inbox.until((m) => m.type === "reply" && m.text === "hi");
    phone.ws.close(1000);
  });

  test("(e) permission requests round trip through the phone", async () => {
    const phone = await helloPhone();

    await client.notification({
      method: "notifications/claude/channel/permission_request",
      params: { request_id: "abcde", tool_name: "Bash", description: "List files", input_preview: '{"command":"ls"}' },
    });
    await phone.inbox.until((m) => m.type === "permission_request" && m.request_id === "abcde");

    phone.ws.send(JSON.stringify({ type: "verdict", request_id: "abcde", behavior: "allow" }));
    const decision = await permissionDecisions.until((d) => d.request_id === "abcde");
    expect(decision.behavior).toBe("allow");

    phone.ws.send(JSON.stringify({ type: "verdict", request_id: "abcde", behavior: "allow" }));
    await phone.inbox.until((m) => m.type === "error" && m.message === "unknown request_id");
    phone.ws.close(1000);
  });

  test("(f) replies made while offline are queued and delivered after hello", async () => {
    const first = await helloPhone();
    first.ws.close(1000);
    await first.closed;

    const offline = await client.callTool({ name: "reply", arguments: { text: "while offline" } });
    expect(await textOf(offline)).toBe("queued (phone offline)");

    const phone = await helloPhone();
    const queued = await phone.inbox.until((m) => m.type === "reply" && m.text === "while offline");
    expect(queued.type).toBe("reply");
    phone.ws.close(1000);
  });

  test("(g) a message before hello closes with 4002", async () => {
    const phone = await openPhone();
    phone.ws.send(JSON.stringify({ type: "utterance", id: "early", text: "too soon" }));
    const closed = await phone.closed;
    expect(closed.code).toBe(4002);
    expect(closed.reason).toBe("hello required");
  });

  test("(h) a second authenticated connection replaces the first with 4000", async () => {
    const first = await helloPhone();
    const second = await helloPhone();

    const closed = await first.closed;
    expect(closed.code).toBe(4000);
    expect(closed.reason).toBe("replaced");
    second.ws.close(1000);
    await second.closed;
  });

  test("(i) tools/list exposes all 13 tools; call and sms require user interaction", async () => {
    const { tools } = await client.listTools();
    expect(tools.map((t) => t.name).sort()).toEqual(
      [
        "reply",
        "phone_open_url",
        "phone_call",
        "phone_send_sms",
        "phone_navigate",
        "phone_set_alarm",
        "phone_set_timer",
        "phone_music",
        "phone_flashlight",
        "computer_open",
        "computer_media",
        "computer_screenshot",
        "computer_lock",
      ].sort(),
    );
    const meta = (name: string) => tools.find((t) => t.name === name)?._meta;
    expect(meta("phone_call")?.["anthropic/requiresUserInteraction"]).toBe(true);
    expect(meta("phone_send_sms")?.["anthropic/requiresUserInteraction"]).toBe(true);
  });

  test("(j) a phone tool forwards an action and reports pending_user_tap", async () => {
    const phone = await helloPhone();
    const call = client.callTool({ name: "phone_set_timer", arguments: { seconds: 300 } });

    const action = await phone.inbox.until((m) => m.type === "action" && m.name === "set_timer");
    expect(action.args).toEqual({ seconds: 300 });
    phone.ws.send(JSON.stringify({ type: "action_result", id: action.id, status: "pending_user_tap", message: "" }));

    expect(await textOf(await call)).toMatch(/^pending_user_tap: /);
    phone.ws.close(1000);
    await phone.closed;
  });

  test("(k) an invalid phone number is rejected without sending an action", async () => {
    const phone = await helloPhone();
    const result = await client.callTool({ name: "phone_call", arguments: { number: "abc" } });
    expect(result.isError).toBe(true);
    expect(phone.inbox.items.some((m) => m.type === "action")).toBe(false);
    phone.ws.close(1000);
    await phone.closed;
  });

  test("(l) with no phone connected a phone tool reports it is not connected", async () => {
    const result = await client.callTool({ name: "phone_music", arguments: { command: "play" } });
    expect(result.isError).toBe(true);
    expect(await textOf(result)).toBe("Phone is not connected to GlassBridge.");
  });
});
