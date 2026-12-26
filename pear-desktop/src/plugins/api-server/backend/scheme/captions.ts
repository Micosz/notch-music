import { z } from '@hono/zod-openapi';

export const CaptionsSchema = z.object({
  videoId: z.string(),
  languageCode: z.string().optional(),
  lines: z.array(
    z.object({ start: z.number(), end: z.number(), text: z.string() }),
  ),
});
