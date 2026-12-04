import { randomUUID } from "node:crypto";
import type { ServerWebSocket } from "bun";
import type { Device } from "./devices";
import { log } from "./log";
import { Outbox } from "./outbox";
import type { HostMessage, PhoneMessage } from "./protocol";

export type ConnData = { device: Device; helloed: boolean };
export type ActionResultMsg = Extract<PhoneMessage, { type: "action_result" }>;

type Socket = ServerWebSocket<ConnData>;

const ACTION_TIMEOUT_MS = 30_000;
const QUEUED_TYPES: Partial<Record<HostMessage["type"], true>> = { reply: true, permission_request: true };

/** The single phone connection, plus offline queueing and pending phone actions. */
export class PhoneLink {
  readonly #outbox = new Outbox();
  readonly #pending = new Map<string, (r: ActionResultMsg) => void>();
  #socket: Socket | null = null;
  #ready = false;

  get connected(): boolean {
    return this.#socket !== null && this.#ready;
  }

  get deviceName(): string | null {
    return this.#socket?.data.device.name ?? null;
  }

  isCurrent(ws: Socket): boolean {
    return ws === this.#socket;
  }

  /** A new authenticated connection replaces the old one. */
  attach(ws: Socket): void {
    const old = this.#socket;
    this.#socket = ws;
    this.#ready = false;
    old?.close(4000, "replaced");
  }

  detach(ws: Socket): void {
    if (ws !== this.#socket) return;
    this.#socket = null;
    this.#ready = false;
  }

  /** Called after the phone's `hello`: welcome first, then the queued messages. */
  hello(ws: Socket, welcome: HostMessage): void {
    this.#ready = true;
    write(ws, welcome);
    for (const m of this.#outbox.drain()) write(ws, m);
  }

  send(m: HostMessage): "sent" | "queued" | "dropped" {
    if (this.connected && this.#socket) {
      write(this.#socket, m);
      return "sent";
    }
    if (QUEUED_TYPES[m.type]) {
      this.#outbox.push(m);
      return "queued";
    }
    return "dropped";
  }

  /** Sends an action to the phone and waits for its action_result. Never queued. */
  request(name: string, args: object, timeoutMs = ACTION_TIMEOUT_MS): Promise<ActionResultMsg> {
    const socket = this.#socket;
    if (!this.connected || !socket) return Promise.reject(new Error("Phone is not connected to GlassBridge."));

    const id = randomUUID();
    const settled = Promise.withResolvers<ActionResultMsg>();
    const timer = setTimeout(() => {
      this.#pending.delete(id);
      settled.reject(new Error(`Phone did not respond within ${Math.round(timeoutMs / 1000)} seconds.`));
    }, timeoutMs);
    this.#pending.set(id, (r) => {
      clearTimeout(timer);
      settled.resolve(r);
    });
    write(socket, { type: "action", id, name, args: args as Record<string, unknown> });
    return settled.promise;
  }

  resolve(result: ActionResultMsg): void {
    const settle = this.#pending.get(result.id);
    if (settle === undefined) {
      log(`action_result for unknown id ${result.id} ignored`);
      return;
    }
    this.#pending.delete(result.id);
    settle(result);
  }
}

function write(ws: Socket, m: HostMessage): void {
  ws.send(JSON.stringify(m));
}
