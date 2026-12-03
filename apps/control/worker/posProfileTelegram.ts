import { posProfileTelegramView, posTelegramEvents, type PosProfileTelegramSettings } from '../../../shared/posProfileTelegram';
import type { Env } from './index';
import { boolean, invalid, object, PosError, respond, type PosContext } from './posApiCore';
import { decryptTelegramToken, encryptTelegramToken, telegramBotTokenPattern, telegramChatIdPattern } from './telegramOrders';

type StoredTelegramSettings = Omit<PosProfileTelegramSettings, 'bot_token' | 'has_bot_token'> & {
  encrypted_bot_token: string | null;
};

export async function readProfileTelegramSettings(env: Env, businessId: string, value: unknown, saved: unknown): Promise<StoredTelegramSettings> {
  const previous = saved && typeof saved === 'object' && !Array.isArray(saved) ? saved as Record<string, unknown> : {};
  const input = value === undefined ? {} : object(value);
  if ('encrypted_bot_token' in input) invalid('Telegram encrypted credentials cannot be supplied by clients');
  const prior = posProfileTelegramView(previous);
  const chat = input.chat_id === undefined ? prior.chat_id : input.chat_id;
  if (typeof chat !== 'string' || (chat.trim() && !telegramChatIdPattern.test(chat.trim())))
    invalid('Enter a valid Telegram chat ID');
  let encrypted = typeof previous.encrypted_bot_token === 'string' ? previous.encrypted_bot_token : null;
  if (input.bot_token === null) encrypted = null;
  else if (input.bot_token !== undefined) {
    if (typeof input.bot_token !== 'string') invalid('Enter a valid Telegram bot token');
    const token = input.bot_token.trim();
    if (token) {
      if (!telegramBotTokenPattern.test(token)) invalid('Enter a valid Telegram bot token');
      encrypted = await encryptTelegramToken(env, businessId, token);
    }
  }
  const events = Object.fromEntries(posTelegramEvents.map(event => [event,
    input[event] === undefined ? prior[event] : boolean(input[event], 'telegram_notifications.' + event),
  ])) as Record<(typeof posTelegramEvents)[number], boolean>;
  if (Object.values(events).some(Boolean) && (!encrypted || !chat.trim()))
    invalid('Set a Telegram bot token and chat ID before enabling close notifications');
  return { ...events, chat_id: chat.trim(), encrypted_bot_token: encrypted };
}

// A selected, authenticated profile session is required. Discovery and ordinary profile
// responses only contain safe metadata; the POS reads credentials explicitly for sending.
export async function readPosTelegramSettings(request: Request, env: Env, context: PosContext) {
  if (request.method !== 'GET') return respond({error: 'Method not allowed', code: 'METHOD_NOT_ALLOWED'}, 405);
  const stored = JSON.parse(context.profile.config_json).telegram_notifications;
  const settings = posProfileTelegramView(stored);
  let token: string | null = null;
  if (settings.has_bot_token) {
    try { token = await decryptTelegramToken(env, context.identity.business_id, stored.encrypted_bot_token); }
    catch { throw new PosError(503, 'TELEGRAM_CREDENTIAL_UNAVAILABLE', 'Save the Telegram bot token again in POS Profile settings.'); }
  }
  const response = respond({ telegram_notifications: {...settings, bot_token: token}, version: context.profile.version });
  response.headers.set('Cache-Control', 'private, no-store');
  return response;
}
