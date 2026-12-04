/** stdout is the MCP transport in channel.ts, so all diagnostics go to stderr. */
export function log(message: string): void {
  console.error(`[glassbridge] ${message}`);
}
