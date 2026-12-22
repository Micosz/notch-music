import { z } from '@hono/zod-openapi';

export const BrowseSchema = z.object({
  browseId: z.string(),
  params: z.string().optional(),
});

export const WatchSchema = z
  .object({
    videoId: z.string().optional(),
    playlistId: z.string().optional(),
    params: z.string().optional(),
  })
  .refine((it) => it.videoId || it.playlistId, {
    message: 'videoId or playlistId is required',
  });
