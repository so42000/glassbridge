import type { CallToolResult, Tool } from "@modelcontextprotocol/sdk/types.js";
import { z } from "zod";

export function toolText(text: string, isError = false): CallToolResult {
  return { content: [{ type: "text", text }], isError };
}

/**
 * MCP input schema for a zod object. Boolean subschemas (`true`) are rewritten to the
 * equivalent `{}` because the MCP type only admits object-valued property schemas.
 */
export function inputSchemaOf(schema: z.ZodType): Tool["inputSchema"] {
  const json = z.toJSONSchema(schema, { io: "input" });
  const properties = Object.fromEntries(
    Object.entries(json.properties ?? {}).map(([key, sub]) => [key, typeof sub === "boolean" ? {} : sub]),
  );
  return { type: "object", properties, required: json.required };
}
