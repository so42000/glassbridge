import { randomUUID } from "node:crypto";
import { readdirSync, statSync, unlinkSync } from "node:fs";
import { hostname } from "node:os";
import { join, resolve } from "node:path";
import { Server } from "@modelcontextprotocol/sdk/server/index.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { CallToolRequestSchema, ListToolsRequestSchema } from "@modelcontextprotocol/sdk/types.js";
import { z } from "zod";
import type { Server as BunServer } from "bun";
import pkg from "../package.json";
import { loadOrCreateCert } from "./cert";
import { listDevices, touchDevice, verifyToken } from "./devices";
import { INSTRUCTIONS } from "./instructions";
import { type ConnData, PhoneLink } from "./link";
import { log } from "./log";
import { OpenRequests } from "./permissions";
import { parsePhoneMessage } from "./protocol";
import { ensureDir, loadConfig, statePath } from "./paths";
import { AuthLimiter } from "./ratelimit";
import { inputSchemaOf, toolText } from "./tool-result";
import { callPhoneTool, phoneTools } from "./tools-phone";
import { computerTools, runComputerTool } from "./tools-computer";

const HOST_DIR = resolve(import.meta.dir, "..");
const INBOX_TTL_MS = 24 * 60 * 60_000;
const MAX_PAYLOAD_BYTES = 65536;

const ReplyArgs = z.object({ text: z.string().min(1).max(2000) });

const PermissionRequestNote = z.object({
  method: z.literal("notifications/claude/channel/permission_request"),
  params: z.object({
    request_id: z.string(),
    tool_name: z.string(),
    description: z.string(),
    input_preview: z.string(),
  }),
});

function cleanInbox(): void {
  const dir = statePath("inbox");
  ensureDir(dir);
  const cutoff = Date.now() - INBOX_TTL_MS;
  for (const name of readdirSync(dir)) {
    const file = join(dir, name);
    if (statSync(file).mtimeMs < cutoff) unlinkSync(file);
  }
}

function isAddrInUse(err: unknown): boolean {
  return err instanceof Error && "code" in err && err.code === "EADDRINUSE";
}

function bearerToken(req: Request): string | null {
  const header = req.headers.get("authorization") ?? "";
  return /^Bearer (.+)$/.exec(header)?.[1] ?? null;
}

async function main(): Promise<void> {
  const { port, bind } = loadConfig();
  const tls = await loadOrCreateCert();
  cleanInbox();

  const link = new PhoneLink();
  const open = new OpenRequests();
  const limiter = new AuthLimiter();

  const mcp = new Server(
    { name: "glassbridge", version: pkg.version },
    {
      capabilities: {
        experimental: { "claude/channel": {}, "claude/channel/permission": {} },
        tools: {},
      },
      instructions: INSTRUCTIONS,
    },
  );

  mcp.setRequestHandler(ListToolsRequestSchema, async () => ({
    tools: [
      {
        name: "reply",
        description: "Speak a short reply to the user on their glasses.",
        inputSchema: inputSchemaOf(ReplyArgs),
      },
      ...phoneTools,
      ...computerTools,
    ],
  }));

  mcp.setRequestHandler(CallToolRequestSchema, async (req) => {
    const { name } = req.params;
    if (name.startsWith("phone_")) return callPhoneTool(link, name, req.params.arguments);
    if (name.startsWith("computer_")) return runComputerTool(name, req.params.arguments);
    if (name !== "reply") return toolText(`unknown tool ${name}`, true);
    const args = ReplyArgs.safeParse(req.params.arguments);
    if (!args.success) return toolText(`invalid arguments: ${args.error.message}`, true);
    const sent = link.send({ type: "reply", id: randomUUID(), text: args.data.text });
    return toolText(sent === "sent" ? "sent" : "queued (phone offline)");
  });

  mcp.setNotificationHandler(PermissionRequestNote, ({ params }) => {
    open.add(params);
    link.send({ type: "permission_request", ...params });
  });

  mcp.onclose = () => process.exit(0);
  await mcp.connect(new StdioServerTransport());

  let server: BunServer<ConnData>;
  try {
    server = Bun.serve<ConnData>({
      hostname: bind,
      port,
      tls: { key: tls.keyPem, cert: tls.certPem },
      fetch(req, srv) {
        if (new URL(req.url).pathname !== "/v1/ws") return new Response("not found", { status: 404 });
        const ip = srv.requestIP(req)?.address ?? "unknown";
        if (!limiter.allowed(ip)) return new Response("too many failed attempts", { status: 429 });
        const token = bearerToken(req);
        const device = token === null ? null : verifyToken(token);
        if (device === null) {
          limiter.fail(ip);
          return new Response("unauthorized", { status: 401 });
        }
        touchDevice(device.id);
        if (srv.upgrade(req, { data: { device, helloed: false } })) return undefined;
        return new Response("upgrade failed", { status: 400 });
      },
      websocket: {
        maxPayloadLength: MAX_PAYLOAD_BYTES,
        open(ws) {
          link.attach(ws);
        },
        async message(ws, raw) {
          if (!link.isCurrent(ws)) return;
          const text = typeof raw === "string" ? raw : new TextDecoder().decode(raw);
          const parsed = parsePhoneMessage(text);
          if (!parsed.ok) {
            ws.send(JSON.stringify({ type: "error", message: parsed.error }));
            return;
          }
          const msg = parsed.msg;
          if (!ws.data.helloed && msg.type !== "hello") {
            ws.close(4002, "hello required");
            return;
          }
          switch (msg.type) {
            case "hello":
              ws.data.helloed = true;
              link.hello(ws, {
                type: "welcome",
                v: 1,
                server_version: pkg.version,
                computer_name: hostname(),
              });
              return;
            case "utterance":
              log(process.env.GLASSBRIDGE_DEBUG === "1" ? `utterance ${msg.id}: ${msg.text}` : `utterance ${msg.id}: ${msg.text.length} chars`);
              await mcp.notification({
                method: "notifications/claude/channel",
                params: {
                  content: msg.text,
                  meta: {
                    chat_id: "glasses",
                    message_id: msg.id,
                    device: (link.deviceName ?? "").replace(/[^A-Za-z0-9_]/g, "_"),
                  },
                },
              });
              ws.send(JSON.stringify({ type: "ack", id: msg.id }));
              return;
            case "verdict":
              if (!open.take(msg.request_id)) {
                ws.send(JSON.stringify({ type: "error", message: "unknown request_id" }));
                return;
              }
              await mcp.notification({
                method: "notifications/claude/channel/permission",
                params: { request_id: msg.request_id, behavior: msg.behavior },
              });
              return;
            case "action_result":
              link.resolve(msg);
              return;
          }
        },
        close(ws) {
          link.detach(ws);
        },
      },
    });
  } catch (err) {
    if (!isAddrInUse(err)) throw err;
    log(`port ${port} already in use — another Claude Code session is already running the glassbridge channel`);
    process.exit(1);
  }

  log(`listening on ${bind}:${server.port}`);
  if (listDevices().length === 0) log(`no paired devices; run "bun run pair" in ${HOST_DIR}`);
}

await main();
