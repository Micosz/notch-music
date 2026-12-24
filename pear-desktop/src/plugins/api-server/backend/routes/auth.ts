import { getConnInfo } from '@hono/node-server/conninfo';
import { createRoute, z } from '@hono/zod-openapi';
import { dialog } from 'electron';
import { sign } from 'hono/jwt';

import { t } from '@/i18n';

import { type APIServerConfig, AuthStrategy } from '../../config';
import { isReadableName, oncePerClient } from '../clients';

import type { JWTPayload } from '../scheme';
import type { HonoApp } from '../types';
import type { BackendContext } from '@/types/contexts';

const routes = {
  request: createRoute({
    method: 'post',
    path: '/auth/{id}',
    summary: '',
    description: '',
    security: [],
    request: {
      params: z.object({
        id: z.string().refine(isReadableName),
      }),
    },
    responses: {
      200: {
        description: 'Success',
        content: {
          'application/json': {
            schema: z.object({
              accessToken: z.string(),
            }),
          },
        },
      },
      403: {
        description: 'Forbidden',
      },
    },
  }),
};

export const register = (
  app: HonoApp,
  { getConfig, setConfig }: BackendContext<APIServerConfig>,
) => {
  const isAllowed = oncePerClient(async (id, origin) => {
    const { response } = await dialog.showMessageBox({
      title: t('plugins.api-server.dialog.request.title'),
      message: t('plugins.api-server.dialog.request.message', {
        origin,
        ID: id,
      }),
      buttons: [
        t('plugins.api-server.dialog.request.buttons.allow'),
        t('plugins.api-server.dialog.request.buttons.deny'),
      ],
      defaultId: 1,
      cancelId: 1,
    });
    return response === 0;
  });

  app.openapi(routes.request, async (ctx) => {
    let config = await getConfig();
    const { id } = ctx.req.param();

    if (config.authorizedClients.includes(id)) {
      // SKIP CHECK
    } else if (config.authStrategy === AuthStrategy.AUTH_AT_FIRST) {
      // A web page asks from this computer's own address, so name the page too
      const from = [getConnInfo(ctx).remote.address, ctx.req.header('Origin')]
        .filter(Boolean)
        .join(', ');
      if (!(await isAllowed(id, from))) {
        ctx.status(403);
        return ctx.body(null);
      }
      // Another client may have been allowed while the question was open
      config = await getConfig();
      if (!config.authorizedClients.includes(id)) {
        setConfig({
          authorizedClients: [...config.authorizedClients, id],
        });
      }
    }
    // Without a question nobody allowed it, so it is not kept as allowed

    const token = await sign(
      {
        id,
        iat: ~~(Date.now() / 1000),
      } satisfies JWTPayload,
      config.secret,
    );

    ctx.status(200);
    return ctx.json({
      accessToken: token,
    });
  });
};
