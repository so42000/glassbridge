/**
 * Bun's WebSocket accepts `{ headers, tls }`, but @types/node's global WebSocket declaration shadows
 * that overload under tsconfig `types: ["bun"]`. This names Bun's constructor shape for the runtime.
 */
export const BunWebSocket = WebSocket as unknown as new (url: string, init: Bun.WebSocketOptions) => WebSocket;
