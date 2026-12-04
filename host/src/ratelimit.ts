const WINDOW_MS = 60_000;
const MAX_FAILURES = 5;
const LOCKOUT_MS = 300_000;

type IpState = { failures: number[]; lockedUntil: number };

/**
 * Per-IP auth throttle. Five failures inside one 60 s window lock the IP for
 * 5 minutes, measured from the first failure of that window.
 */
export class AuthLimiter {
  readonly #now: () => number;
  readonly #byIp = new Map<string, IpState>();

  constructor(now: () => number = Date.now) {
    this.#now = now;
  }

  allowed(ip: string): boolean {
    return this.#now() >= (this.#byIp.get(ip)?.lockedUntil ?? 0);
  }

  fail(ip: string): void {
    const now = this.#now();
    const state = this.#byIp.get(ip) ?? { failures: [], lockedUntil: 0 };
    state.failures = state.failures.filter((t) => t > now - WINDOW_MS);
    state.failures.push(now);
    if (state.failures.length >= MAX_FAILURES) {
      state.lockedUntil = state.failures[0] + LOCKOUT_MS;
      state.failures = [];
    }
    this.#byIp.set(ip, state);
  }
}
