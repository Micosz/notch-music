import type {
  CaptionTrack,
  PlayerCaptionsTracklistRenderer,
} from '@/types/get-player-response';

export type CaptionLine = { start: number; end: number; text: string };

/** YouTube's own caption format, `fmt=json3`. */
export type CaptionFile = {
  events?: {
    tStartMs?: number;
    dDurationMs?: number;
    segs?: { utf8?: string }[];
  }[];
};

const isAutomatic = (track: CaptionTrack) => track.kind === 'asr';
const isIn = (language: string) => (track: CaptionTrack) =>
  track.languageCode.split('-')[0] === language;

/** Which captions to show for a video, and where its Thai ones are. */
export const pickCaptions = (
  captions: Partial<PlayerCaptionsTracklistRenderer> | undefined,
  videoType: string | undefined,
) => {
  // A song has its lyrics, and guessed captions of singing are mostly wrong
  if (videoType === 'MUSIC_VIDEO_TYPE_ATV') return null;
  const tracks = captions?.captionTracks ?? [];
  const written = tracks.filter((track) => !isAutomatic(track));
  const handMadeFirst = [...written, ...tracks.filter(isAutomatic)];

  const audio = captions?.audioTracks?.[captions.defaultAudioTrackIndex ?? 0];
  const preset = tracks[audio?.defaultCaptionTrackIndex ?? -1];
  const original = preset
    ? handMadeFirst.find((it) => it.languageCode === preset.languageCode)
    : (handMadeFirst.find(isIn('th')) ??
      handMadeFirst.find(isIn('en')) ??
      handMadeFirst[0]);
  if (!original) return null;
  if (videoType === 'MUSIC_VIDEO_TYPE_OMV' && isAutomatic(original)) {
    return null;
  }

  const translated = original.isTranslatable
    ? `${original.baseUrl}&tlang=th`
    : undefined;
  return {
    languageCode: original.languageCode,
    url: original.baseUrl,
    thaiUrl: isIn('th')(original)
      ? undefined
      : (handMadeFirst.find(isIn('th'))?.baseUrl ?? translated),
  };
};

/** Only the words and their times in seconds, one line at a time. */
export const toLines = (file: CaptionFile | null | undefined) => {
  const lines: CaptionLine[] = [];
  for (const event of file?.events ?? []) {
    const text = (event.segs ?? [])
      .map((seg) => seg.utf8 ?? '')
      .join('')
      .replace(/\s+/g, ' ')
      .trim();
    if (!text) continue;

    const start = (event.tStartMs ?? 0) / 1000;
    const end = ((event.tStartMs ?? 0) + (event.dDurationMs ?? 0)) / 1000;
    const last = lines.at(-1);
    if (last?.start === start) {
      last.text += ` ${text}`;
      last.end = Math.max(last.end, end);
      continue;
    }
    // Automatic captions keep a line on screen below the next one
    if (last) last.end = Math.min(last.end, start);
    lines.push({ start, end, text });
  }
  return lines;
};
