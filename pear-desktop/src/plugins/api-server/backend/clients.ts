/**
 * Every copy of the notch used to connect under one of these names. They are
 * public, and an allowed name gets a token without a question.
 */
const SHARED_NAMES = ['boringNotch', 'notchWindows'];

export const withoutSharedNames = (clients: string[]) =>
  clients.filter((id) => !SHARED_NAMES.includes(id));

/** Shown in the question, so it must not be able to rewrite or hide part of it. */
export const isReadableName = (id: string) =>
  /^[^\p{C}\p{Zl}\p{Zp}]{1,100}$/u.test(id);

type Ask = (id: string, origin?: string) => Promise<boolean>;

const MAX_OPEN_QUESTIONS = 3;

/**
 * A client that gives up and asks again joins the question that is still open.
 * With too many of them open, new clients are refused without a question.
 */
export const oncePerClient = (ask: Ask): Ask => {
  const open = new Map<string, Promise<boolean>>();

  return (id, origin) => {
    let answer = open.get(id);
    if (!answer) {
      if (open.size >= MAX_OPEN_QUESTIONS) return Promise.resolve(false);
      answer = ask(id, origin).finally(() => open.delete(id));
      open.set(id, answer);
    }
    return answer;
  };
};
