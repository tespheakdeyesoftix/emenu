# POS Profile Telegram notifications

Admin control now has a Telegram Notification tab in each POS Profile. This release stores and exposes configuration only. The API does not send messages and no POS app code is changed.

## Storage and admin updates

The existing pos_profiles.config_json holds telegram_notifications. No migration or new table is required. Settings remain business/profile scoped. They are immediately copied to active and pending configuration when a profile is saved, even during open sales or cashier shifts; other pending accounting settings keep their existing activation rules.

Use the existing POST /api/admin/pos/profiles or PATCH /api/admin/pos/profiles/{id}, with the regular profile configuration plus:

```json
{
  "config": {
    "telegram_notifications": {
      "bot_token": "123456789:YOUR_BOT_TOKEN",
      "chat_id": "-1001234567890",
      "sale_closed": true,
      "cashier_shift_closed": true,
      "working_day_closed": true
    }
  }
}
```

Include the other required profile fields when sending config. All event flags default to false. Bot token and chat ID must be present before any event is enabled. Chat IDs accept a numeric user/group ID or an @public_channel username.

An omitted or blank bot_token keeps the saved token. A null bot_token removes it; first disable all event flags. Omitting telegram_notifications preserves existing settings for older clients. Admin profile responses, POS profile lists and /context only return the chat ID, flags and has_bot_token. Neither the plaintext nor encrypted token is returned there. The bot token is encrypted with the existing business-scoped Telegram AES-GCM encryption.

## POS project handoff

With a selected, authenticated profile session, read:

```http
GET /api/integrations/pos/v1/settings/telegram-notifications
Authorization: Bearer <profile-session-token>
```

The response has Cache-Control: private, no-store:

```json
{
  "telegram_notifications": {
    "chat_id": "-1001234567890",
    "sale_closed": true,
    "cashier_shift_closed": true,
    "working_day_closed": true,
    "has_bot_token": true,
    "bot_token": "123456789:YOUR_BOT_TOKEN"
  },
  "version": 42
}
```

Without a saved token, bot_token is null. Discovery sessions cannot read this endpoint. Assigned register staff can read the settings for their selected profile, which allows them to send close notifications. A profile_id or business_id in query parameters cannot select another profile. This endpoint is GET-only; changes use the authorized admin profile API.

In the separate POS project, refresh these settings on profile refresh/version changes and before sending close notifications. Use the corresponding event flag after a successful sale, cashier shift or working day close. Implement message layout, retries and deduplication in that project. Keep the token out of logs, receipts and exports; use OS-secured storage if offline delivery needs it. No live Telegram request is made by this backend feature.
