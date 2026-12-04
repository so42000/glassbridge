import type { Server } from "bun";
import { loadOrCreateCert } from "./cert";
import { listDevices, revokeDevice } from "./devices";
import { candidateAddresses } from "./net";
import { PairingSession, pairingUri, pairReply } from "./pairing";
import { loadConfig } from "./paths";
import { renderQr } from "./qr";

const PAIR_WINDOW_MS = 5 * 60_000;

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

export async function main(argv: string[]): Promise<number> {
  const [cmd, arg] = argv;
  switch (cmd) {
    case "pair":
      return pair();
    case "devices":
      return devices();
    case "revoke":
      return revoke(arg);
    default:
      console.error("usage: glassbridge <pair | devices | revoke <id>>");
      return 1;
  }
}

if (import.meta.main) {
  process.exitCode = await main(process.argv.slice(2));
}
