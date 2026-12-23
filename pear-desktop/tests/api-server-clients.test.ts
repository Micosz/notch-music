import { test, expect } from '@playwright/test';

import {
  oncePerClient,
  withoutSharedNames,
} from '../src/plugins/api-server/backend/clients';

test('API server - names that every notch shared are no longer allowed', () => {
  expect(
    withoutSharedNames(['boringNotch', 'my-remote', 'notchWindows']),
  ).toEqual(['my-remote']);
  expect(withoutSharedNames(['boringNotch-Mac-1f'])).toEqual([
    'boringNotch-Mac-1f',
  ]);
});

test('API server - a client that asks again joins the open question', async () => {
  const answers: ((isAllowed: boolean) => void)[] = [];
  const ask = oncePerClient(
    () => new Promise<boolean>((resolve) => answers.push(resolve)),
  );

  const first = ask('mac', '10.0.0.2');
  const again = ask('mac', '10.0.0.2');
  const other = ask('pc', '127.0.0.1');
  expect(answers).toHaveLength(2);

  answers[0](true);
  answers[1](false);
  expect(await Promise.all([first, again, other])).toEqual([true, true, false]);

  void ask('mac', '10.0.0.2');
  expect(answers).toHaveLength(3);
});
