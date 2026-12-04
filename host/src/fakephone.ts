/**
 * Stand-in for the iPhone app, for exercising the host without hardware.
 *   bun src/fakephone.ts --pair "glassbridge://pair?v=1&a=...&fp=...&c=..."
 *   bun src/fakephone.ts            (connects using the saved pairing)
 * stdin: `y` / `n` answer the oldest pending permission; any other line is an utterance.
 */
import { randomUUID } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
import { createInterface } from "node:readline";
import { connect as tlsConnect } from "node:tls";
import { z } from "zod";
import { ensureDir, stateDir, statePath } from "./paths";
import { BunWebSocket } from "./ws";

const SavedPairing = z.object({
  addresses: z.array(z.string()),
  fp: z.string(),
  token: z.string(),
  device_id: z.string(),
});
type SavedPairing = z.infer<typeof SavedPairing>;

const HostMsg = z.discriminatedUnion("type", [
  z.object({ type: z.literal("welcome") }),
  z.object({ type: z.literal("ack") }),
  z.object({ type: z.literal("reply"), text: z.string() }),
  z.object({
    type: z.literal("permission_request"),
    request_id: z.string(),
    tool_name: z.string(),
    description: z.string(),
    input_preview: z.string(),
  }),
  z.object({ type: z.literal("action"), id: z.string(), name: z.string(), args: z.record(z.string(), z.unknown()) }),
  z.object({ type: z.literal("error"), message: z.string() }),
]);

const normalizeFp = (fp: string): string => fp.replace(/:/g, "").toLowerCase();

function splitAddress(addr: string): [string, number] {
  const i = addr.lastIndexOf(":");
  return [addr.slice(0, i), Number(addr.slice(i + 1))];
}

/** Reads the certificate the address presents; the pairing URI's fingerprint is the trust anchor. */
function peerFingerprint(addr: string): Promise<string> {
  const [host, port] = splitAddress(addr);
  const done = Promise.withResolvers<string>();
  const socket = tlsConnect({ host, port, rejectUnauthorized: false }, () => {
    done.resolve(socket.getPeerCertificate().fingerprint256 ?? "");
    socket.end();
  });
  socket.on("error", (err) => done.reject(err));
  return done.promise;
}

/** First address whose presented certificate matches the pinned fingerprint. */
async function pinnedAddress(addresses: string[], fp: string): Promise<string> {
  for (const addr of addresses) {
    const seen = await peerFingerprint(addr).catch(() => "");
    if (seen !== "" && normalizeFp(seen) === normalizeFp(fp)) return addr;
  }
  throw new Error("Fingerprint mismatch: no address presents the pinned certificate.");
}

async function pair(uri: string): Promise<void> {
  const u = new URL(uri);
  const addresses = (u.searchParams.get("a") ?? "").split(",").filter((a) => a !== "");
  const fp = u.searchParams.get("fp") ?? "";
  const code = u.searchParams.get("c") ?? "";
  const addr = await pinnedAddress(addresses, fp);

  const res = await fetch(`https://${addr}/v1/pair`, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ code, device_name: "fakephone" }),
    tls: { rejectUnauthorized: false },
  });
  if (!res.ok) throw new Error(`pairing failed: HTTP ${res.status}`);
  const body = z.object({ device_id: z.string(), token: z.string() }).parse(await res.json());

  ensureDir(stateDir());
  const saved: SavedPairing = { addresses, fp, token: body.token, device_id: body.device_id };
  writeFileSync(statePath("fakephone.json"), JSON.stringify(saved, null, 2), { mode: 0o600 });
  console.log(`Paired fakephone with ${addr} (${body.device_id})`);
}

async function run(): Promise<void> {
  const parsed = SavedPairing.safeParse(JSON.parse(readFileSync(statePath("fakephone.json"), "utf8")));
  if (!parsed.success) throw new Error('no saved pairing; run with --pair "<uri>" first');
  const saved = parsed.data;
  const addr = await pinnedAddress(saved.addresses, saved.fp);

  const pending: string[] = [];
  const ws = new BunWebSocket(`wss://${addr}/v1/ws`, {
    headers: { Authorization: `Bearer ${saved.token}` },
    tls: { rejectUnauthorized: false },
  });
  const send = (m: object): void => ws.send(JSON.stringify(m));

  ws.onopen = () => {
    send({ type: "hello", v: 1, app_version: "fakephone" });
    // Stdin is read only once the socket is open: sending on a CONNECTING socket throws.
    const rl = createInterface({ input: process.stdin });
    rl.on("line", (line) => {
      const text = line.trim();
      if (text === "") return;
      const answer = text === "y" || text === "n" ? text : null;
      const requestId = answer === null ? undefined : pending.shift();
      if (answer !== null && requestId !== undefined) {
        send({ type: "verdict", request_id: requestId, behavior: answer === "y" ? "allow" : "deny" });
      } else {
        send({ type: "utterance", id: randomUUID(), text });
      }
    });
    rl.on("close", () => ws.close(1000));
  };
  ws.onmessage = (e) => {
    const msg = HostMsg.safeParse(JSON.parse(String(e.data)));
    if (!msg.success) return console.log("[error] unrecognized host message");
    switch (msg.data.type) {
      case "welcome":
        return console.log("[welcome] connected");
      case "ack":
        return;
      case "reply":
        return console.log(`[reply] ${msg.data.text}`);
      case "permission_request": {
        const r = msg.data;
        pending.push(r.request_id);
        return console.log(`[permission ${r.request_id}] ${r.tool_name}: ${r.description} | ${r.input_preview} (y/n)`);
      }
      case "action":
        console.log(`[action] ${msg.data.name} ${JSON.stringify(msg.data.args)}`);
        return send({ type: "action_result", id: msg.data.id, status: "done", message: "fakephone simulated" });
      case "error":
        return console.log(`[error] ${msg.data.message}`);
    }
  };
  ws.onclose = (e) => {
    console.log(`[closed] ${e.code} ${e.reason}`);
    process.exit(0);
  };
}

const [cmd, arg] = process.argv.slice(2);
if (cmd === "--pair" && arg !== undefined) {
  await pair(arg);
} else if (cmd === undefined) {
  await run();
} else {
  console.error('usage: bun src/fakephone.ts [--pair "<uri>"]');
  process.exit(2);
}
