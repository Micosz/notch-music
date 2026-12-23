/**
 * Every copy of the notch used to connect under one of these names. They are
 * public, and an allowed name gets a token without a question.
 */
const SHARED_NAMES = ['boringNotch', 'notchWindows'];

export const withoutSharedNames = (clients: string[]) =>
  clients.filter((id) => !SHARED_NAMES.includes(id));

type Ask = (id: string, origin?: string) => Promise<boolean>;

/** A client that gives up and asks again joins the question that is still open. */
export const oncePerClient = (ask: Ask): Ask => {
  const open = new Map<string, Promise<boolean>>();

  return (id, origin) => {
    let answer = open.get(id);
    if (!answer) {
      answer = ask(id, origin).finally(() => open.delete(id));
      open.set(id, answer);
    }
    return answer;
  };
};
