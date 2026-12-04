import os, { type NetworkInterfaceInfo } from "node:os";

/** Interface name → addresses, as returned by `os.networkInterfaces()`. */
export type InterfaceMap = Record<string, NetworkInterfaceInfo[] | undefined>;

/** Lower rank is preferred: RFC1918, then Tailscale CGNAT 100.64/10, then everything else. */
function rank(ip: string): number {
  const [a, b] = ip.split(".").map(Number);
  if (a === 10 || (a === 192 && b === 168) || (a === 172 && b >= 16 && b <= 31)) return 0;
  if (a === 100 && b >= 64 && b <= 127) return 1;
  return 2;
}

function isLinkLocalOrDocker(ip: string): boolean {
  return ip.startsWith("169.254.") || ip.startsWith("172.17.");
}

export function candidateAddresses(port: number, ifaces: InterfaceMap = os.networkInterfaces()): string[] {
  const ips: string[] = [];
  for (const list of Object.values(ifaces)) {
    for (const info of list ?? []) {
      if (info.internal || String(info.family) !== "IPv4") continue;
      if (isLinkLocalOrDocker(info.address)) continue;
      ips.push(info.address);
    }
  }
  return ips.sort((x, y) => rank(x) - rank(y)).map((ip) => `${ip}:${port}`);
}
