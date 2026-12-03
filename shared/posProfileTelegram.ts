export const posTelegramEvents = ['sale_closed', 'cashier_shift_closed', 'working_day_closed'] as const;
export type PosTelegramEvent = (typeof posTelegramEvents)[number];

export type PosProfileTelegramSettings = Record<PosTelegramEvent, boolean> & {
  chat_id: string;
  has_bot_token?: boolean;
  // Write-only on profile updates. Empty/omitted keeps the saved token; null removes it.
  bot_token?: string | null;
};

export const defaultPosTelegramSettings: PosProfileTelegramSettings = {
  chat_id: '', sale_closed: false, cashier_shift_closed: false, working_day_closed: false,
};

// Whitelist response fields so credentials cannot escape through profile lists or /context.
export function posProfileTelegramView(value: unknown): PosProfileTelegramSettings {
  const input = value && typeof value === 'object' && !Array.isArray(value)
    ? value as Record<string, unknown> : {};
  return {
    chat_id: typeof input.chat_id === 'string' ? input.chat_id : '',
    sale_closed: input.sale_closed === true,
    cashier_shift_closed: input.cashier_shift_closed === true,
    working_day_closed: input.working_day_closed === true,
    has_bot_token: typeof input.encrypted_bot_token === 'string' && input.encrypted_bot_token.length > 0,
  };
}
