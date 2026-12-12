# POS Profile working-day time limits

Settings are stored in the existing profile `config_json`/`pending_config_json`; no migration is required. Create or update profiles using the existing Admin Control profile endpoints.

| Configuration field | Default |
| --- | --- |
| `working_day_warning_enabled` | `true` |
| `working_day_warning_hours` | `12` |
| `working_day_stop_sales_enabled` | `true` |
| `working_day_stop_sales_hours` | `20` |

Hours must be whole numbers from 1 through 8760. The settings operate independently and only apply when `working_day_enabled` is true. Elapsed time starts at the current branch working day's `opened_at`, rather than its business date or the cashier shift opening time.

The time-limit settings take effect from the latest saved configuration, including while other profile settings remain pending. Older admin clients that omit these fields preserve the saved values.

## POS context

`GET /api/integrations/pos/v1/context` returns the effective settings in `profile.config` and a top-level `working_day_limits` value:

```json
{
  "working_day_limits": {
    "working_day_id": "posd_example",
    "opened_at": "2026-12-11T08:00:00.000Z",
    "warning_at": "2026-12-11T20:00:00.000Z",
    "stop_sales_at": "2026-12-12T04:00:00.000Z",
    "warning_due": true,
    "sales_blocked": false
  }
}
```

`working_day_limits` is `null` when there is no open working day or working days are disabled. Disabled thresholds have a null deadline and a false state. Thresholds become due at the configured elapsed duration. API timestamps remain ISO 8601; user-facing dates should display as DD/MM/YYYY.

## Sale writes

At the cutoff, the POS API returns HTTP 409 with code `WORKING_DAY_SALES_STOPPED` for new sales and new item submissions. It also guards saved store-sale imports against new or increased items. Retrying an already committed idempotent command remains safe.

Existing bills can still be paid, printed, cancelled, and closed so the working day can be closed and a new one opened. Editing existing item selections through a fresh item submission also requires the working day to be within the limit. The time limit does not apply to Admin Control's backend invoice workflow.

This change does not modify the POS app. The POS client should use `warning_due` to display its warning and `sales_blocked` to disable new sales locally. Server enforcement applies when a write reaches the API; preventing new sales while disconnected requires the POS client's own handling of these settings and deadlines.
