/** Plugins whose own code in the page saves their options, such as the volume. */
const SAVED_FROM_PAGE = [
  'captions-selector',
  'custom-output-device',
  'precise-volume',
  'video-toggle',
];

/** What a page may save for a plugin. It can never turn one on or off. */
export const optionsFromPage = (plugin: string, options: object) => {
  if (!SAVED_FROM_PAGE.includes(plugin)) return undefined;
  return Object.fromEntries(
    Object.entries(options).filter(([key]) => key !== 'enabled'),
  );
};

const SIGN_IN_HOSTS = ['accounts.google.com', 'consent.google.com'];
const MUSIC_DOMAIN = '\u0079\u006f\u0075\u0074\u0075\u0062\u0065.com';

/** The window can be led to any page, but only these get the app's own code. */
export const isAppPage = ({
  protocol,
  hostname,
}: Pick<Location, 'protocol' | 'hostname'>) =>
  protocol === 'file:' || // The page shown without internet
  (protocol === 'https:' &&
    (hostname === MUSIC_DOMAIN ||
      hostname.endsWith(`.${MUSIC_DOMAIN}`) ||
      SIGN_IN_HOSTS.includes(hostname)));

/** The commands behind the buttons of the Windows notifications. */
const LINK_COMMANDS = ['previous', 'play', 'pause', 'next'];

/** Any web page can hold a link to the app, so links do no more than this. */
export const isLinkCommand = (command: string) =>
  LINK_COMMANDS.includes(command);
