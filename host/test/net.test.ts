import { describe, expect, test } from "bun:test";
import type { NetworkInterfaceInfo } from "node:os";
import { candidateAddresses } from "../src/net";

function iface(address: string, internal = false): NetworkInterfaceInfo {
  const base = { address, netmask: "255.255.255.0", mac: "00:00:00:00:00:00", internal, cidr: null };
  return address.includes(":") ? { ...base, family: "IPv6", scopeid: 0 } : { ...base, family: "IPv4" };
}

describe("candidateAddresses", () => {
  test("keeps usable IPv4 addresses, RFC1918 first, then Tailscale, and drops the rest", () => {
    const ifaces = {
      lo: [iface("127.0.0.1", true)],
      docker0: [iface("172.17.0.1")],
      link: [iface("169.254.3.4")],
      tailscale0: [iface("100.90.1.2")],
      wlan0: [iface("192.168.1.5"), iface("fe80::1")],
    };
    expect(candidateAddresses(47820, ifaces)).toEqual(["192.168.1.5:47820", "100.90.1.2:47820"]);
  });
});
