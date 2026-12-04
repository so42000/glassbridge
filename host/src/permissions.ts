/** A tool-approval prompt relayed from Claude Code; all fields are verbatim strings. */
export type PermissionRequest = {
  request_id: string;
  tool_name: string;
  description: string;
  input_preview: string;
};

const TTL_MS = 600_000;

/** Request IDs awaiting a phone verdict. An ID is consumed by `take` and expires after 10 minutes. */
export class OpenRequests {
  readonly #now: () => number;
  readonly #openedAt = new Map<string, number>();

  constructor(now: () => number = Date.now) {
    this.#now = now;
  }

  add(r: PermissionRequest): void {
    const now = this.#now();
    for (const [id, at] of this.#openedAt) {
      if (now - at > TTL_MS) this.#openedAt.delete(id);
    }
    this.#openedAt.set(r.request_id, now);
  }

  take(id: string): boolean {
    const at = this.#openedAt.get(id);
    if (at === undefined) return false;
    this.#openedAt.delete(id);
    return this.#now() - at <= TTL_MS;
  }
}
