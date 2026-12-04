import { z } from "zod";
import type { PermissionRequest } from "./permissions";

const Hello = z.object({
  type: z.literal("hello"),
  v: z.literal(1),
  app_version: z.string(),
});

const Utterance = z.object({
  type: z.literal("utterance"),
  id: z.string().min(1).max(64),
  text: z.string().min(1).max(4000),
});

const Verdict = z.object({
  type: z.literal("verdict"),
  request_id: z.string().regex(/^[a-km-z]{5}$/),
  behavior: z.enum(["allow", "deny"]),
});

const ActionResult = z.object({
  type: z.literal("action_result"),
  id: z.string(),
  status: z.enum(["done", "pending_user_tap", "failed"]),
  message: z.string().max(500),
});

const PhoneMessageSchema = z.discriminatedUnion("type", [Hello, Utterance, Verdict, ActionResult]);

export type PhoneMessage = z.infer<typeof PhoneMessageSchema>;

export type ParseResult = { ok: true; msg: PhoneMessage } | { ok: false; error: string };

export function parsePhoneMessage(raw: string): ParseResult {
  let json: unknown;
  try {
    json = JSON.parse(raw);
  } catch {
    return { ok: false, error: "invalid JSON" };
  }
  const parsed = PhoneMessageSchema.safeParse(json);
  if (!parsed.success) return { ok: false, error: parsed.error.issues[0]?.message ?? "invalid message" };
  return { ok: true, msg: parsed.data };
}

/** Host → phone messages. */
export type HostMessage =
  | { type: "welcome"; v: 1; server_version: string; computer_name: string }
  | { type: "ack"; id: string }
  | { type: "reply"; id: string; text: string }
  | ({ type: "permission_request" } & PermissionRequest)
  | { type: "action"; id: string; name: string; args: Record<string, unknown> }
  | { type: "error"; message: string };
