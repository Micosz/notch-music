import { test, expect } from '@playwright/test';

import {
  isReadableName,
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

test('API server - too many open questions refuse new clients only', async () => {
  const answers: ((isAllowed: boolean) => void)[] = [];
  const ask = oncePerClient(
    () => new Promise<boolean>((resolve) => answers.push(resolve)),
  );

  const first = ask('1');
  void ask('2');
  void ask('3');
  expect(await ask('4')).toBe(false);
  expect(answers).toHaveLength(3);

  const again = ask('1');
  answers[0](true);
  expect(await Promise.all([first, again])).toEqual([true, true]);

  void ask('4');
  expect(answers).toHaveLength(4);
});

test('API server - names that could change the question are refused', () => {
  for (const id of [
    'notchWindows-PC-1f',
    'boringNotch-เครื่องมาร์ค-1f',
    'my remote',
  ]) {
    expect(isReadableName(id)).toBe(true);
  }
  for (const id of ['', 'a\nb', 'a\u202eb', 'a\u2028b', 'a'.repeat(101)]) {
    expect(isReadableName(id)).toBe(false);
  }
});
