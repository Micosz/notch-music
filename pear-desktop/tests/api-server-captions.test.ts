import { test, expect } from '@playwright/test';

import {
  pickCaptions,
  toLines,
} from '../src/plugins/api-server/backend/captions';

const track = (languageCode: string, kind = '', isTranslatable = true) => ({
  baseUrl: `https://x/${languageCode}${kind}?v=1`,
  name: { runs: [] },
  vssId: '',
  languageCode,
  kind,
  isTranslatable,
});

test('Captions - the video says which language comes first', () => {
  const captionTracks = [track('th'), track('ja', 'asr'), track('ja')];
  const audioTracks = [
    { captionTrackIndices: [0, 1, 2], defaultCaptionTrackIndex: 1 },
  ];
  expect(pickCaptions({ captionTracks, audioTracks }, undefined)).toEqual({
    languageCode: 'ja',
    url: 'https://x/ja?v=1',
    thaiUrl: 'https://x/th?v=1',
  });
});

test('Captions - otherwise Thai, then English, then any', () => {
  const pick = (...captionTracks: ReturnType<typeof track>[]) =>
    pickCaptions({ captionTracks }, undefined);

  expect(pick(track('ja'), track('en'), track('th'))).toEqual({
    languageCode: 'th',
    url: 'https://x/th?v=1',
    thaiUrl: undefined,
  });
  expect(pick(track('ja'), track('en-GB', 'asr'))).toEqual({
    languageCode: 'en-GB',
    url: 'https://x/en-GBasr?v=1',
    thaiUrl: 'https://x/en-GBasr?v=1&tlang=th',
  });
  expect(pick(track('ko', '', false))?.thaiUrl).toBeUndefined();
  expect(pick()).toBeNull();
  expect(pickCaptions(undefined, undefined)).toBeNull();
});

test('Captions - songs use their lyrics instead', () => {
  const automatic = { captionTracks: [track('en', 'asr')] };
  const written = { captionTracks: [track('en')] };
  expect(pickCaptions(automatic, 'MUSIC_VIDEO_TYPE_OMV')).toBeNull();
  expect(pickCaptions(written, 'MUSIC_VIDEO_TYPE_OMV')).not.toBeNull();
  expect(pickCaptions(written, 'MUSIC_VIDEO_TYPE_ATV')).toBeNull();
  expect(
    pickCaptions(automatic, 'MUSIC_VIDEO_TYPE_PODCAST_EPISODE'),
  ).not.toBeNull();
});

test('Captions - one line at a time, with only its words and times', () => {
  const event = (
    tStartMs: number,
    dDurationMs: number,
    ...words: string[]
  ) => ({
    tStartMs,
    dDurationMs,
    segs: words.map((utf8) => ({ utf8 })),
  });
  expect(
    toLines({
      events: [
        { tStartMs: 0, dDurationMs: 9000 },
        event(1000, 4000, 'one', ' two\nthree'),
        event(2500, 10, '\n'),
        event(3000, 1000, 'four'),
        event(3000, 2000, 'five'),
      ],
    }),
  ).toEqual([
    { start: 1, end: 3, text: 'one two three' },
    { start: 3, end: 5, text: 'four five' },
  ]);
  expect(toLines(null)).toEqual([]);
});
