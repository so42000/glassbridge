# GlassBridge

GlassBridge is a voice bridge from Ray-Ban Meta glasses to a Claude Code session on your own computer. Double-tap the glasses touchpad, or press the capture button, and speak. Your speech goes to Claude Code through the iPhone. Claude's replies are spoken back through the glasses. When Claude wants to run a tool, the prompt is spoken and you answer "approve" or "deny".

## What it is

```mermaid
flowchart LR
  G[Ray-Ban Meta] -- BLE: DAT Inputs double-tap --> P[iPhone app]
  G <-- Bluetooth HFP/A2DP: mic + TTS --> P
  P <-- wss + pinned cert + device token --> H[glassbridge channel server<br/>Bun, spawned by Claude Code]
  H <-- MCP stdio: channel events, tools, permission relay --> C[Claude Code terminal session]
  H -- argv subprocess --> OS[PC: playerctl/wpctl/PowerShell...]
```

- **Computer:** a Bun channel server (`host/`) that Claude Code starts as an MCP server. It exposes the phone tools and the computer tools, and relays permission prompts.
- **iPhone:** the GlassBridge app (`ios/`). It pairs with the computer, connects over a pinned TLS socket, listens to the glasses, speaks replies, and runs phone actions.

## Security model

- **Pinned TLS and per-device tokens.** The phone trusts only the computer's certificate fingerprint from the pairing QR. Each paired phone gets its own bearer token. The computer stores only the SHA-256 hash of each token. Revoke a device with `bun run revoke <device-id>`; list IDs with `bun run devices`.
- **Pairing needs two actions.** You scan the QR shown by `bun run pair`, then tap Pair on the phone. Nothing else can pair.
- **Permissions go through Claude Code.** Every tool use is subject to Claude Code's permission rules. Prompts are relayed to the glasses for voice approval. Phone calls and SMS always require confirmation on the phone, and they finish in iOS UI (`requiresUserInteraction`).
- **Logging.** The host writes operational messages to stderr only. It never logs tokens, pairing codes, or full permission previews. The phone keeps the transcript in memory only.
- **Analytics.** DAT analytics are opted out (`MWDAT.Analytics.OptOut=true`).
- **Trust boundary.** The paired computer can trigger phone actions (open a link, set an alarm or timer, control music, toggle the flashlight) without a phone-side approval. Calls and SMS are the exception: they always need confirmation on the phone. Pair only your own computer.
- **Do not bypass prompts if you want voice approvals.** Do not run Claude Code with `--dangerously-skip-permissions`, and do not use auto permission mode. Either setting skips the prompts that GlassBridge relays to the glasses.

## PC setup (Windows and Linux)

1. Install Bun.
   - Windows: `winget install Oven-sh.Bun`.
   - Linux: download the release zip from github.com/oven-sh/bun/releases and verify it against `SHASUMS256.txt`.
2. Set up the host:
   ```
   cd host
   bun install --frozen-lockfile
   bun run doctor
   bun run register
   ```
   `register` prints the `claude mcp add --scope user glassbridge` command. It asks before running it, and separately asks before adding `mcp__glassbridge__reply` to `~/.claude/settings.json`.
3. Linux helpers: install `playerctl`, `wireplumber` or `pipewire-pulse`, and a screenshot tool. `doctor` reports what is missing.
4. Windows: on first run, Windows Firewall asks about the server. Allow it on private networks.

## Pair the iPhone

Run `bun run pair` in `host/`. Scan the QR with the iPhone Camera app, open GlassBridge, and tap Pair.

## Start

```
claude --dangerously-load-development-channels server:glassbridge
```

Channels are a research preview, so this flag is required. It bypasses the channel allowlist for this one entry (`server:glassbridge`) only.

## Install the iPhone app without a Mac

1. In GitHub Actions, download the `GlassBridge-unsigned-ipa` artifact from a green `ios.yml` run. Check the IPA against its `GlassBridge-unsigned.ipa.sha256` file.
2. On Windows, install iTunes and iCloud from apple.com (not the Microsoft Store). Install AltServer.
3. Install AltStore on the iPhone with AltServer. On the iPhone, enable Settings › Privacy & Security › Developer Mode.
4. Open the IPA in AltStore.
5. AltStore refreshes the 7-day signature when the PC running AltServer is on the same Wi-Fi network.

## Glasses

Open Meta AI › Apps, find GlassBridge under Developer Mode apps, then open GlassBridge Settings and tap Register. Wait until GlassBridge shows the glasses as connected before opening a session.

## Using it

- Double-tap the touchpad, or press the capture button, to talk.
- Say "approve" or "deny" when GlassBridge asks.
- If the phone is locked, phone actions that need the app in front (open a link, call, navigate, SMS) arrive as a notification. Tap it to run the action.
- Permission prompts also appear as notifications with Approve and Deny buttons, and in the app's Approvals section.

## Away from home (optional)

Put the PC and the iPhone on the same Tailscale tailnet, then run `bun run pair` again so the QR includes the `100.x` address. This path is untested. Tailscale addresses are not covered by `NSAllowsLocalNetworking`, so iOS may reject the connection.

## Limits

- No camera. The app is built for free Apple signing, so camera features are not available.
- Apple Music only. There is no system volume control.
- The PC and a Claude Code session must be running. GlassBridge cannot wake the computer.
- The sideloaded app needs re-signing every 7 days with AltStore.
