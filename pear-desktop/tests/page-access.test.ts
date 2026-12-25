import { test, expect } from '@playwright/test';

import { isAppPage, isLinkCommand, optionsFromPage } from '../src/page-access';
import { isFromAnotherSite } from '../src/plugins/api-server/backend/clients';

const MUSIC_DOMAIN = '\u0079\u006f\u0075\u0074\u0075\u0062\u0065.com';

test('Pages - only the music site, its sign-in and the error page get the app', () => {
  for (const url of [
    `https://music.${MUSIC_DOMAIN}/watch?v=1`,
    `https://consent.${MUSIC_DOMAIN}/m`,
    'https://accounts.google.com/ServiceLogin',
    'file:///app/error.html',
  ]) {
    expect(isAppPage(new URL(url)), url).toBe(true);
  }
  for (const url of [
    `http://music.${MUSIC_DOMAIN}/`,
    `https://${MUSIC_DOMAIN}.example.com/`,
    `https://my${MUSIC_DOMAIN}/`,
    'https://sites.google.com/view/x',
    'https://example.com/',
  ]) {
    expect(isAppPage(new URL(url)), url).toBe(false);
  }
});

test('Pages - options are saved, but no plugin is turned on or opened up', () => {
  expect(optionsFromPage('precise-volume', { savedVolume: 5 })).toEqual({
    savedVolume: 5,
  });
  expect(optionsFromPage('video-toggle', { enabled: true })).toEqual({});
  expect(optionsFromPage('downloader', { enabled: true })).toBeUndefined();
  expect(
    optionsFromPage('api-server', { authStrategy: 'NONE' }),
  ).toBeUndefined();
});

test('Links - only the buttons of the notifications work', () => {
  expect(['previous', 'play', 'pause', 'next'].every(isLinkCommand)).toBe(true);
  expect(['clearQueue', 'like', 'watch', ''].some(isLinkCommand)).toBe(false);
});

test('API server - without a question, other web pages are refused', () => {
  // Programs such as the notch, and the server's own page
  expect(isFromAnotherSite('127.0.0.1:26538')).toBe(false);
  expect(isFromAnotherSite('MicIn.local:26538')).toBe(false);
  expect(isFromAnotherSite('[::1]:26538')).toBe(false);
  expect(isFromAnotherSite('localhost:26538', 'http://localhost:26538')).toBe(
    false,
  );
  expect(isFromAnotherSite('192.168.1.59', 'https://192.168.1.59')).toBe(false);

  expect(isFromAnotherSite('127.0.0.1:26538', 'https://example.com')).toBe(
    true,
  );
  expect(isFromAnotherSite('127.0.0.1:26538', 'http://127.0.0.1:3000')).toBe(
    true,
  );
  expect(isFromAnotherSite('127.0.0.1:26538', 'null')).toBe(true);
  expect(
    isFromAnotherSite('evil.example:26538', 'http://evil.example:26538'),
  ).toBe(true);
  expect(isFromAnotherSite(undefined)).toBe(true);
});
