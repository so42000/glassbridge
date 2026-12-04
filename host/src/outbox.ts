import type { HostMessage } from "./protocol";

const MAX_ITEMS = 20;
const TTL_MS = 600_000;

type Entry = { at: number; msg: HostMessage };

/** Holds messages while no phone is connected: newest 20, each kept 10 minutes. */
export class Outbox {
  readonly #now: () => number;
  #items: Entry[] = [];

  constructor(now: () => number = Date.now) {
    this.#now = now;
  }

  push(msg: HostMessage): void {
    this.#items.push({ at: this.#now(), msg });
    if (this.#items.length > MAX_ITEMS) this.#items.splice(0, this.#items.length - MAX_ITEMS);
  }

  drain(): HostMessage[] {
    const now = this.#now();
    const live = this.#items.filter((e) => now - e.at <= TTL_MS).map((e) => e.msg);
    this.#items = [];
    return live;
  }
}
