// Minimal DER encoder for the handful of X.509 structures GlassBridge emits.

type Bytes = Uint8Array<ArrayBuffer>;

function concat(parts: Uint8Array[]): Bytes {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let offset = 0;
  for (const p of parts) {
    out.set(p, offset);
    offset += p.length;
  }
  return out;
}

function encodeLength(n: number): Bytes {
  if (n < 0x80) return Uint8Array.of(n);
  const bytes: number[] = [];
  for (let v = n; v > 0; v = Math.floor(v / 256)) bytes.unshift(v & 0xff);
  return Uint8Array.of(0x80 | bytes.length, ...bytes);
}

export function tlv(tag: number, content: Uint8Array): Bytes {
  return concat([Uint8Array.of(tag), encodeLength(content.length), content]);
}

export function seq(...parts: Uint8Array[]): Bytes {
  return tlv(0x30, concat(parts));
}

export function set(...parts: Uint8Array[]): Bytes {
  return tlv(0x31, concat(parts));
}

export function bitString(bytes: Uint8Array): Bytes {
  return tlv(0x03, concat([Uint8Array.of(0), bytes]));
}

export function utf8String(s: string): Bytes {
  return tlv(0x0c, new TextEncoder().encode(s));
}

/** INTEGER from an unsigned big-endian magnitude (leading zeros stripped, sign byte added when needed). */
export function integer(magnitude: Uint8Array): Bytes {
  let start = 0;
  while (start < magnitude.length - 1 && magnitude[start] === 0) start++;
  const body = magnitude.subarray(start);
  const needsSignByte = (body[0] & 0x80) !== 0;
  return tlv(0x02, needsSignByte ? concat([Uint8Array.of(0), body]) : body);
}

export function oid(dotted: string): Bytes {
  const arcs = dotted.split(".").map(Number);
  const bytes: number[] = [40 * arcs[0] + arcs[1]];
  for (const arc of arcs.slice(2)) {
    const groups = [arc & 0x7f];
    for (let v = arc >>> 7; v > 0; v >>>= 7) groups.unshift((v & 0x7f) | 0x80);
    bytes.push(...groups);
  }
  return tlv(0x06, Uint8Array.from(bytes));
}

/** UTCTime (YYMMDDHHMMSSZ). Valid only for years 1950–2049. */
export function utcTime(d: Date): Bytes {
  const pad = (n: number) => String(n).padStart(2, "0");
  const s =
    pad(d.getUTCFullYear() % 100) +
    pad(d.getUTCMonth() + 1) +
    pad(d.getUTCDate()) +
    pad(d.getUTCHours()) +
    pad(d.getUTCMinutes()) +
    pad(d.getUTCSeconds()) +
    "Z";
  return tlv(0x17, new TextEncoder().encode(s));
}
