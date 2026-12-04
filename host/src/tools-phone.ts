import type { CallToolResult, Tool } from "@modelcontextprotocol/sdk/types.js";
import { z } from "zod";
import type { PhoneLink } from "./link";
import { inputSchemaOf, toolText } from "./tool-result";

const PHONE_NUMBER_STRIP = /[\s\-().]/g;
const PHONE_NUMBER = /^\+?[0-9]{3,15}$/;
const BLOCKED_URL_SCHEMES: Partial<Record<string, true>> = {
  javascript: true,
  file: true,
  data: true,
  about: true,
  blob: true,
};

const PhoneNumber = z
  .string()
  .transform((s) => s.replace(PHONE_NUMBER_STRIP, ""))
  .pipe(z.string().regex(PHONE_NUMBER, "number must be 3-15 digits, optionally starting with +"));

const Label = z.string().max(40).optional();

/** Only the inputs the phone is willing to act on; anything else is rejected before any action is sent. */
function isAllowedUrl(raw: string): boolean {
  try {
    const scheme = new URL(raw).protocol.slice(0, -1);
    return BLOCKED_URL_SCHEMES[scheme] !== true;
  } catch {
    return false;
  }
}

interface PhoneToolDef {
  tool: string;
  action: string;
  description: string;
  args: z.ZodType<object>;
  requiresUserInteraction?: true;
}

const PHONE_TOOL_DEFS: PhoneToolDef[] = [
  {
    tool: "phone_open_url",
    action: "open_url",
    description: "Open a web link on the user's iPhone.",
    args: z.object({ url: z.string().refine(isAllowedUrl, "url must be a web or other safe link") }),
  },
  {
    tool: "phone_call",
    action: "call",
    description: "Call a phone number on the user's iPhone. The user must confirm on the phone.",
    args: z.object({ number: PhoneNumber }),
    requiresUserInteraction: true,
  },
  {
    tool: "phone_send_sms",
    action: "send_sms",
    description: "Send a text message from the user's iPhone. The user must confirm on the phone.",
    args: z.object({ to: PhoneNumber, body: z.string().min(1).max(1000) }),
    requiresUserInteraction: true,
  },
  {
    tool: "phone_navigate",
    action: "navigate",
    description: "Start navigation to a destination on the user's iPhone.",
    args: z.object({
      destination: z.string().min(1).max(200),
      mode: z.enum(["driving", "walking", "transit"]).default("driving"),
    }),
  },
  {
    tool: "phone_set_alarm",
    action: "set_alarm",
    description: "Set an alarm on the user's iPhone for a 24-hour HH:MM time.",
    args: z.object({ time: z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/), label: Label }),
  },
  {
    tool: "phone_set_timer",
    action: "set_timer",
    description: "Start a timer on the user's iPhone.",
    args: z.object({ seconds: z.number().int().min(1).max(86400), label: Label }),
  },
  {
    tool: "phone_music",
    action: "music",
    description: "Controls the Apple Music app only: play, pause, next or previous track on the user's iPhone.",
    args: z.object({ command: z.enum(["play", "pause", "next", "previous"]) }),
  },
  {
    tool: "phone_flashlight",
    action: "flashlight",
    description: "Turn the user's iPhone flashlight on or off.",
    args: z.object({ on: z.boolean() }),
  },
];

export const phoneTools: Tool[] = PHONE_TOOL_DEFS.map((def) => ({
  name: def.tool,
  description: def.description,
  inputSchema: inputSchemaOf(def.args),
  ...(def.requiresUserInteraction === true ? { _meta: { "anthropic/requiresUserInteraction": true } } : {}),
}));

/** Forwards one phone_* tool call to the phone and maps its action_result to the MCP result. */
export async function callPhoneTool(link: PhoneLink, name: string, rawArgs: unknown): Promise<CallToolResult> {
  const def = PHONE_TOOL_DEFS.find((d) => d.tool === name);
  if (def === undefined) return toolText(`unknown tool ${name}`, true);

  const args = def.args.safeParse(rawArgs);
  if (!args.success) return toolText(`invalid arguments: ${args.error.message}`, true);

  let result;
  try {
    result = await link.request(def.action, args.data);
  } catch (err) {
    return toolText(err instanceof Error ? err.message : String(err), true);
  }
  if (result.status === "done") return toolText(`done: ${result.message}`);
  if (result.status === "pending_user_tap") {
    return toolText(
      "pending_user_tap: a notification is waiting on the phone; the user must tap it to finish.",
    );
  }
  return toolText(`failed: ${result.message}`, true);
}
