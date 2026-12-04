import { once } from "node:events";
import { createRequire } from "node:module";

const WebSocket = createRequire(new URL("../apps/control/package.json", import.meta.url))("ws");

export function currencyExchangeCases({
  test,
  assert,
  prepare,
  fixture,
  request,
  status,
  setup,
  randomUUID,
  start,
  write,
  read,
  closeShift,
  reconciliation,
  account,
  login,
  proofFor,
  emailFor,
  runtime,
}) {
  async function fxFixture(name) {
    const f = await fixture(name);
    await prepare(
      "UPDATE businesses SET secondary_exchange_rate=4000 WHERE id=?",
      f.business,
    ).run();
    const path = setup + "/currency-exchanges";
    const call = (
      method = "GET",
      body,
      expected = 200,
      key,
      token = f.token,
      suffix = "",
    ) =>
      request(path + suffix, token, method, body, key).then((response) =>
        status(response, expected),
      );
    const add = (
      rate,
      from = "USD",
      to = "KHR",
      expected = 201,
      key = randomUUID(),
    ) =>
      call(
        "POST",
        { from_currency: from, to_currency: to, exchange_rate: rate },
        expected,
        key,
      );
    return { ...f, call, add, path };
  }

  test("Currency exchange on a POS plan follows Selling page visibility", async () => {
    const f = await fxFixture("fx-selling-plan");
    const token = await start(await f.profile("Register"), f.discovery);
    await prepare("INSERT INTO subscription_plans(id,code,name,pos_enabled,features_json) VALUES (?,?,?,1,'[]')",
      f.business, f.business, "POS only").run();
    await prepare("INSERT INTO business_subscriptions(id,business_id,plan_id,status) VALUES (?,?,?,'active')",
      f.business, f.business, f.business).run();
    await prepare("UPDATE businesses SET currency='KHR',secondary_currency='USD' WHERE id=?", f.business).run();
    const path = "/settings/exchange-rate";
    const quote = { base_currency: "KHR", khr_per_usd: "4150" };
    const saved = await write(token, path, quote, 201);
    assert.equal(saved.inverse_rate_decimal, "4150");
    assert.equal((await f.call()).currency_exchanges[0].id, saved.id);

    for (const [pages, modules] of [[["currencyExchange"], []], [[], ["selling"]]]) {
      await prepare("UPDATE businesses SET disabled_control_pages_json=?,disabled_control_modules_json=? WHERE id=?",
        JSON.stringify(pages), JSON.stringify(modules), f.business).run();
      assert.equal((await write(token, path, quote, 403)).code, "CONTROL_PAGE_DISABLED");
    }
    await prepare("UPDATE businesses SET disabled_control_pages_json='[]',disabled_control_modules_json='[]' WHERE id=?", f.business).run();
    await prepare("UPDATE subscription_plans SET pos_enabled=0 WHERE id=?", f.business).run();
    assert.equal((await write(token, path, quote, 403)).code, "PLAN_POS_DISABLED");
    assert.equal(await prepare("SELECT COUNT(*) AS n FROM currency_exchanges WHERE business_id=?", f.business).first("n"), 1);
  });

  test("Currency exchange settings save in the base direction, audit each operator and notify a second branch", async () => {
    const f = await fxFixture("fx-register-settings");
    const writer = await start(await f.profile("Owner register"), f.discovery);
    const secondBranch = f.business + "_second";
    await prepare("INSERT INTO branches(id,business_id,slug,name) VALUES(?,?,?,?)",
      secondBranch, f.business, "second", "Second branch").run();
    const secondProfile = await status(await request(setup + "/profiles", f.token, "POST",
      { name: "Second register", branch_id: secondBranch, config: f.settings }), 201);
    const reader = await start(secondProfile, f.discovery);
    const path = "/settings/exchange-rate";
    const url = new URL("/api/integrations/pos/v1/online-orders/ws", await runtime().ready);
    url.protocol = "ws:";
    const socket = new WebSocket(url, { headers: { authorization: "Bearer " + reader } });
    const next = () => once(socket, "message", { signal: AbortSignal.timeout(10000) });
    try {
      await once(socket, "open", { signal: AbortSignal.timeout(10000) });
      const quote = { base_currency: "USD", khr_per_usd: "4100" };
      const event = next();
      const key = randomUUID();
      const first = await write(writer, path, quote, 201, key);
      assert.deepEqual(JSON.parse((await event)[0]), { type: "exchange_rate.changed" });
      assert.equal((await read(reader, path)).secondary_exchange_rate, "4100");
      assert.equal(first.created_by, f.owner);
      assert.equal(first.created_by_name, f.owner);
      assert.equal(first.from_currency, "USD");
      assert.equal(first.exchange_rate_decimal, "4100");
      assert.equal((await write(writer, path, quote, 200, key)).id, first.id);
      await write(writer, path, { ...quote, created_by: "someone-else" }, 400);
      for (const rate of ["0.99999999999999999999999999", 0, -2, "1000000000.000000000001"])
        await write(writer, path, { ...quote, khr_per_usd: rate }, 400);
      await write(writer, path, { ...quote, base_currency: "KHR" }, 409);
      await write(writer, path, quote, 405, randomUUID(), "PUT");
      await prepare("UPDATE businesses SET currency='KHR',secondary_currency='USD' WHERE id=?", f.business).run();
      const inverse = await write(writer, path, { base_currency: "KHR", khr_per_usd: "4100" });
      assert.equal(inverse.from_currency, "KHR");
      assert.equal(inverse.to_currency, "USD");
      assert.equal(inverse.exchange_rate_decimal, "0.000243902439024390243902439024390243902439024390243902439024");
      assert.equal(inverse.inverse_rate_decimal, "4100");
      assert.equal((await read(reader, "/context")).business.secondary_exchange_rate, inverse.exchange_rate_decimal);
      const parity = await write(writer, path, { base_currency: "KHR", khr_per_usd: "1" });
      assert.equal(parity.exchange_rate_decimal, "1");
      assert.equal((await f.call()).currency_exchanges.length, 3);
      const change = { base_currency: "KHR", khr_per_usd: "4200" };
      for (const role of ["manager", "editor"]) {
        const user = f.business + "-" + role;
        await account(user, f.business, role);
        await prepare("INSERT INTO pos_profile_grants(business_id,profile_id,user_id) VALUES (?,?,?)",
          f.business, secondProfile.id, user).run();
        const staff = await start(secondProfile, await login(user, f.business));
        assert.equal((await read(staff, "/context")).operator.permissions.allow_change_currency_exchange_rate, false);
        assert.equal((await write(staff, path, change, 403)).code, "PERMISSION_DENIED");
        await prepare("UPDATE users SET permissions=json_set(COALESCE(permissions,'{}'),'$.allow_change_currency_exchange_rate',json('true')) WHERE id=?", user).run();
        assert.equal((await read(staff, "/context")).operator.permissions.allow_change_currency_exchange_rate, true);
        const row = await write(staff, path, change);
        assert.equal(row.created_by, user);
        assert.equal(row.created_by_name, user);
        assert.equal((await read(writer, path)).secondary_exchange_rate, row.exchange_rate_decimal);
        if (role === "editor") {
          await prepare("DELETE FROM pos_profile_grants WHERE business_id=? AND user_id=?", f.business, user).run();
          await write(staff, path, change, 403);
        }
      }
      await write(null, path, change, 401);
      assert.equal((await f.call()).currency_exchanges.length, 5);
    } finally {
      socket.terminate();
    }
  });

  test("Currency exchange admin CORS allows the idempotency header needed by browser saves", async () => {
    const response = await request(setup + "/currency-exchanges", null, "OPTIONS", undefined, undefined, {
      Origin: "https://admin.test",
      "Access-Control-Request-Method": "POST",
      "Access-Control-Request-Headers": "authorization,content-type,idempotency-key",
    });
    assert.equal(response.status, 204);
    assert.equal(response.headers.get("access-control-allow-origin"), "https://admin.test");
    const allowed = response.headers.get("access-control-allow-headers").split(",").map(value => value.trim().toLowerCase());
    for (const header of ["authorization", "content-type", "idempotency-key"]) assert.ok(allowed.includes(header), header);
  });

  test("Currency exchange permission controls admin writes and revocation immediately, while retaining read access", async () => {
    const f = await fxFixture("fx-admin-permission");
    const user = f.business + "-manager";
    await account(user, f.business, "manager");
    const manager = (await status(await request("/api/auth/login", null, "POST", {
      email: emailFor(user), passwordProof: proofFor(emailFor(user)), authVersion: "client-pbkdf2-sha256-v1",
    }), 200)).token;
    assert.equal((await f.call()).can_change_exchange_rate, true);
    assert.equal((await f.call("GET", undefined, 200, undefined, manager)).can_change_exchange_rate, false);
    const body = { base_currency: "USD", khr_per_usd: "4100" };
    await f.call("POST", body, 403, randomUUID(), manager);
    const editPermission = async enabled => {
      const member = (await status(await request("/api/admin/users", f.token), 200)).users.find(row => row.id === user);
      await status(await request("/api/admin/users/" + user, f.token, "PATCH", {
        name: member.name, role: member.role, username: "", profile_ids: member.profile_ids,
        permissions: { ...member.permissions, allow_change_currency_exchange_rate: enabled },
      }), 200);
    };
    await editPermission(true);
    assert.equal((await f.call("GET", undefined, 200, undefined, manager)).can_change_exchange_rate, true);
    const key = randomUUID();
    const saved = await f.call("POST", body, 201, key, manager);
    assert.equal(saved.created_by, user);
    assert.equal(saved.exchange_rate_decimal, "4100");
    await editPermission(false);
    await f.call("POST", body, 403, key, manager);
    await f.call("POST", { from_currency: "USD", to_currency: "KHR", exchange_rate: "4200" }, 403, randomUUID(), manager);
    const after = await f.call("GET", undefined, 200, undefined, manager);
    assert.equal(after.can_change_exchange_rate, false);
    assert.equal(after.currency_exchanges.length, 1);
  });

  test("Currency exchange admin quote input fixes the main-to-secondary pair and calculates KHR reciprocals", async () => {
    const f = await fxFixture("fx-admin-quote");
    const save = (base_currency, khr_per_usd, expected = 201, key = randomUUID()) =>
      f.call("POST", { base_currency, khr_per_usd }, expected, key);
    const token = await start(await f.profile("Admin quote"), f.discovery);
    const usd = await save("USD", "4000");
    assert.equal(usd.from_currency, "USD");
    assert.equal(usd.to_currency, "KHR");
    assert.equal(usd.exchange_rate_decimal, "4000");
    assert.equal(usd.inverse_rate_decimal, "0.00025");
    assert.equal(usd.created_by, f.owner);
    assert.equal((await save("KHR", "4100", 409)).code, "SETTINGS_CHANGED");
    await prepare("UPDATE businesses SET currency='KHR',secondary_currency='USD' WHERE id=?", f.business).run();
    assert.equal((await save("USD", "4100", 409)).code, "SETTINGS_CHANGED");
    for (const [quote, reciprocal] of [
      ["4000", "0.00025"],
      ["4010", "0.000249376558603491271820448877805486284289276807980049875312"],
      ["4100", "0.000243902439024390243902439024390243902439024390243902439024"],
      ["4027", "0.000248323814253786938167370250807052396324807549043953315123"],
    ]) {
      const key = randomUUID();
      const saved = await save("KHR", quote, 201, key);
      assert.equal(saved.from_currency, "KHR");
      assert.equal(saved.to_currency, "USD");
      assert.equal(saved.exchange_rate_decimal, reciprocal);
      assert.equal(saved.inverse_rate_decimal, quote);
      assert.equal((await save("KHR", quote, 200, key)).id, saved.id);
      assert.equal((await f.call()).current_rate.exchange_rate_decimal, reciprocal);
      assert.equal((await f.call()).current_rate.inverse_rate_decimal, quote);
      assert.equal((await read(token, "/context")).business.secondary_exchange_rate, reciprocal);
    }
    assert.equal((await f.call()).currency_exchanges.length, 5);
    // A retry returns the committed record even if the business currency changed afterwards.
    const key = randomUUID();
    const saved = await save("KHR", "4100", 201, key);
    await prepare("UPDATE businesses SET currency='USD',secondary_currency='KHR' WHERE id=?", f.business).run();
    assert.equal((await save("KHR", "4100", 200, key)).id, saved.id);
    assert.equal((await save("USD", "4100", 409, key)).code, "IDEMPOTENCY_CONFLICT");
  });

  test("Currency exchange admin quote input rejects invalid or forged rates without adding history", async () => {
    const f = await fxFixture("fx-admin-invalid-quote");
    for (const value of [0, -4000, "0.00025", "1/4000", "", "NaN", "Infinity", "1000000001", "4".repeat(81)])
      await f.call("POST", { base_currency: "USD", khr_per_usd: value }, 400, randomUUID());
    for (const extra of [{ business_id: "other" }, { created_by: "other" }, { from_currency: "KHR", to_currency: "USD", exchange_rate: "0.00025" }])
      await f.call("POST", { base_currency: "USD", khr_per_usd: "4000", ...extra }, 400, randomUUID());
    await f.call("POST", { base_currency: "EUR", khr_per_usd: "4000" }, 400, randomUUID());
    await f.call("POST", { base_currency: "USD" }, 400, randomUUID());
    await f.call("POST", { khr_per_usd: "4000" }, 400, randomUUID());
    assert.equal((await f.call()).currency_exchanges.length, 0);
  });

  test("Currency exchange history falls back to business settings and changes POS context without changing eMenu", async () => {
    const f = await fxFixture("fx-fallback"),
      profile = await f.profile("FX register"),
      token = await start(profile, f.discovery);
    let listing = await f.call();
    assert.deepEqual(listing.currency_exchanges, []);
    assert.equal(listing.current_rate.source, "business");
    assert.equal(listing.current_rate.exchange_rate, 4000);
    assert.equal(
      (await read(token, "/context")).business.secondary_exchange_rate,
      "4000",
    );
    const before = await status(
      await request("/api/public/businesses/" + f.business + "/menu", null),
      200,
    );
    assert.equal(before.business.secondaryExchangeRate, 4000);
    const first = await f.add(4100);
    assert.equal(first.exchange_rate, 4100);
    assert.ok(first.created_at);
    assert.equal(first.created_by, f.owner);
    assert.equal(
      (await read(token, "/context")).business.secondary_exchange_rate,
      "4100",
    );
    listing = await f.call();
    assert.equal(listing.current_rate.source, "history");
    assert.equal(listing.current_rate.record_id, first.id);
    assert.equal(
      (
        await status(
          await request("/api/public/businesses/" + f.business + "/menu", null),
          200,
        )
      ).business.secondaryExchangeRate,
      4000,
    );
    assert.equal(
      await prepare(
        "SELECT secondary_exchange_rate FROM businesses WHERE id=?",
        f.business,
      ).first("secondary_exchange_rate"),
      4000,
    );
    const second = await f.add(4200);
    assert.notEqual(second.id, first.id);
    assert.equal(
      (await read(token, "/context")).business.secondary_exchange_rate,
      "4200",
    );
    const form = await status(
      await request(
        setup + "/sales/form-context?branch_id=" + f.branch,
        f.token,
      ),
      200,
    );
    assert.equal(
      Number(form.secondary_exchange_rate),
      4200,
      "admin sales and POS share the latest POS rate",
    );
  });

  test("Currency exchange history is append-only at API and database level, including protected server timestamps", async () => {
    const f = await fxFixture("fx-append-only");
    const first = await f.add("4100");
    for (const method of ["PATCH", "PUT", "DELETE"]) {
      await f.call(method, { exchange_rate: 4200 }, 405, undefined, f.token);
      await f.call(
        method,
        { exchange_rate: 4200 },
        405,
        undefined,
        f.token,
        "/" + first.id,
      );
    }
    await assert.rejects(
      prepare(
        "UPDATE currency_exchanges SET exchange_rate=4200 WHERE id=?",
        first.id,
      ).run(),
      /CURRENCY_EXCHANGE_APPEND_ONLY/,
    );
    await assert.rejects(
      prepare("DELETE FROM currency_exchanges WHERE id=?", first.id).run(),
      /CURRENCY_EXCHANGE_APPEND_ONLY/,
    );
    for (const extra of [
      { created_at: "2999-01-01" },
      { business_id: "other" },
      { created_by: "other" },
    ])
      await f.call(
        "POST",
        {
          from_currency: "USD",
          to_currency: "KHR",
          exchange_rate: 4200,
          ...extra,
        },
        400,
        randomUUID(),
      );
    for (const rate of [
      0,
      -1,
      null,
      true,
      "NaN",
      "Infinity",
      "",
      [],
      {},
      1e-10,
      1e10,
    ])
      await f.add(rate, "USD", "KHR", 400);
    await f.add(4100, "USD", "USD", 400);
    await f.add(4100, "EUR", "KHR", 400);
    const next = await f.add(4200);
    assert.equal((await f.call()).currency_exchanges.length, 2);
    assert.equal((await f.call()).current_rate.record_id, next.id);
    await prepare("DELETE FROM businesses WHERE id=?", f.business).run();
    assert.equal(
      await prepare(
        "SELECT COUNT(*) AS n FROM currency_exchanges WHERE business_id=?",
        f.business,
      ).first("n"),
      0,
      "tenant deletion still cascades",
    );
  });

  test("Currency exchange retries are idempotent and an old retry cannot supersede a later rate", async () => {
    const f = await fxFixture("fx-retry"),
      key = randomUUID();
    const first = await f.add(4100, "USD", "KHR", 201, key),
      latest = await f.add(4200);
    const repeated = await f.add("4100", "USD", "KHR", 200, key);
    assert.equal(repeated.id, first.id);
    await f.add(4300, "USD", "KHR", 409, key);
    assert.equal((await f.call()).current_rate.record_id, latest.id);
    assert.equal((await f.call()).currency_exchanges.length, 2);
    await f.call(
      "POST",
      { from_currency: "USD", to_currency: "KHR", exchange_rate: 4300 },
      400,
    );
  });

  test("Currency exchange chooses created date descending with insertion-order ties and paginates without scanning old history", async () => {
    const f = await fxFixture("fx-order");
    const insert = (id, rate, date) =>
      prepare(
        `INSERT INTO currency_exchanges(id,business_id,from_currency,to_currency,exchange_rate,created_at,created_by,created_by_name,idempotency_key)
      VALUES(?,?,'USD','KHR',?,?,?,?,?)`,
        id,
        f.business,
        rate,
        date,
        f.owner,
        f.owner,
        id,
      ).run();
    await insert("fx-order-first", 4000, "2026-12-03T00:00:00.000Z");
    await insert("fx-order-last", 4100, "2026-12-03T00:00:00.000Z");
    await insert("fx-order-old", 9999, "2001-01-01T00:00:00.000Z");
    const first = await f.call(
      "GET",
      undefined,
      200,
      undefined,
      f.token,
      "?page_size=1&page=1",
    );
    const second = await f.call(
      "GET",
      undefined,
      200,
      undefined,
      f.token,
      "?page_size=1&page=2",
    );
    assert.equal(first.currency_exchanges[0].id, "fx-order-last");
    assert.equal(first.has_more, true);
    assert.equal(second.currency_exchanges[0].id, "fx-order-first");
    assert.equal(second.current_rate.exchange_rate, 4100);
    await prepare(
      `WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<500)
      INSERT INTO currency_exchanges(id,business_id,from_currency,to_currency,exchange_rate,created_at,created_by,created_by_name,idempotency_key)
      SELECT 'old_fx_'||i,?,'USD','KHR',3000,'2000-01-01T00:00:00.000Z',?,?,'old_fx_'||i FROM n`,
      f.business,
      f.owner,
      f.owner,
    ).run();
    const result = await prepare(
      "SELECT exchange_rate FROM currency_exchanges WHERE business_id=? ORDER BY created_at DESC,rowid DESC LIMIT 1",
      f.business,
    ).all();
    assert.equal(result.results[0].exchange_rate, 4100);
    assert.ok(result.meta.rows_read <= 5, JSON.stringify(result.meta));
  });

  test("Currency exchange preserves entered decimal precision through history, retries and register snapshots", async () => {
    const f = await fxFixture("fx-precision");
    const token = await start(await f.profile("Precision register"), f.discovery);
    const key = randomUUID();
    const original = "2.48323814253786912345678901234567891e-4";
    const direct = "0.000248323814253786912345678901234567891";
    const result = await f.add(original, "KHR", "USD", 201, key);
    assert.equal(result.exchange_rate_decimal, direct);
    assert.equal(result.inverse_rate_decimal, "4027.000000000000418743370937661290622141653261182059440696417805");
    assert.equal((await f.add(direct, "KHR", "USD", 200, key)).id, result.id);
    await f.add(direct + "1", "KHR", "USD", 409, key);
    assert.equal((await f.call()).currency_exchanges[0].exchange_rate_decimal, direct);
    assert.equal((await read(token, "/context")).business.secondary_exchange_rate, result.inverse_rate_decimal);
    await prepare("UPDATE businesses SET currency='KHR',secondary_currency='USD' WHERE id=?", f.business).run();
    assert.equal((await f.call()).current_rate.exchange_rate_decimal, direct);
    assert.equal((await read(token, "/context")).business.secondary_exchange_rate, direct);
  });

  test("Currency exchange preserves 1/4027 at the 80-character limit through D1, context, shifts and checkout", async () => {
    const f = await fxFixture("fx-4027-max-precision");
    // Independently rounded 1/4027 to 78 decimal places: the full 80-character contract.
    const exact = "0.000248323814253786938167370250807052396324807549043953315122920288055624534393";
    assert.equal(exact.length, 80);
    const key = randomUUID();
    const saved = await f.add(exact, "KHR", "USD", 201, key);
    assert.equal(saved.exchange_rate_decimal, exact);
    assert.equal(saved.inverse_rate_decimal, "4027");
    assert.equal((await f.add(exact, "KHR", "USD", 200, key)).id, saved.id);
    assert.deepEqual(await prepare(
      "SELECT exchange_rate_decimal AS rate,typeof(exchange_rate_decimal) AS storage FROM currency_exchanges WHERE business_id=? AND id=?",
      f.business, saved.id,
    ).first(), { rate: exact, storage: "text" });
    await f.add(exact + "1", "KHR", "USD", 400);
    assert.equal((await f.call()).currency_exchanges.length, 1);

    await prepare("UPDATE businesses SET currency='KHR',secondary_currency='USD' WHERE id=?", f.business).run();
    await prepare("UPDATE products SET allow_change_price=1 WHERE business_id=? AND id=?", f.business, f.product).run();
    const khr = await status(await request(setup + "/payment-types", f.token, "POST", {
      name: "Cash KHR", payment_type_group: "Cash", currency: "KHR",
    }), 201);
    const profile = await f.profile("Maximum precision", {
      working_day_enabled: false, cashier_shift_enabled: true,
      payment_types: [...f.settings.payment_types, { id: khr.id, currency: "KHR", allow_cash_float: false }],
      default_payment_type_id: khr.id,
    });
    const token = await start(profile, f.discovery);
    const current = (await f.call()).current_rate;
    assert.equal(current.exchange_rate_decimal, exact);
    assert.equal(current.inverse_rate_decimal, "4027");
    assert.equal((await read(token, "/context")).business.secondary_exchange_rate, exact);
    const shift = await write(token, "/cashier-shifts", {});
    assert.equal(shift.exchange_rate, exact);
    const sale = await write(token, "/sales", {
      lines: [{ ...f.line, base_price_override_minor: 4027, price_change_reason: "Exchange precision verification" }],
    });
    assert.equal(sale.currency, "KHR");
    assert.equal(sale.total_minor, 4027);
    assert.equal(sale.secondary_exchange_rate, exact);
    const paid = await write(token, "/sales/" + sale.id + "/checkout", {
      revision: sale.revision,
      expected_total_minor: 4027,
      payments: [f.tender(100)], // USD 1.00 pays KHR 4027 exactly after currency-unit rounding.
    }, 200);
    assert.equal(paid.status, "paid");
    assert.equal(paid.secondary_exchange_rate, exact);
    assert.equal((await read(token, "/sales/" + sale.id)).secondary_exchange_rate, exact);
    assert.equal((await read(token, "/cashier-shifts/" + shift.id)).exchange_rate, exact);
  });

  test("Currency exchange stores 4027 exactly and derives a 60-place KHR-to-USD context rate", async () => {
    const f = await fxFixture("fx-4027-reciprocal");
    const expected = "0.000248323814253786938167370250807052396324807549043953315123";
    const saved = await f.add("4027", "USD", "KHR");
    assert.equal(saved.exchange_rate_decimal, "4027");
    assert.equal(saved.inverse_rate_decimal, expected);
    const token = await start(await f.profile("Exact source rate"), f.discovery);
    assert.equal((await read(token, "/context")).business.secondary_exchange_rate, "4027");
    await prepare("UPDATE businesses SET currency='KHR',secondary_currency='USD' WHERE id=?", f.business).run();
    assert.equal((await read(token, "/context")).business.secondary_exchange_rate, expected);
    assert.equal((await f.call()).current_rate.exchange_rate_decimal, expected);
    assert.equal((await f.call()).current_rate.inverse_rate_decimal, "4027");
  });

  test("Currency exchange keeps an exact business fallback through a settings save from an older client", async () => {
    const f = await fxFixture("fx-business-precision");
    const token = await start(await f.profile("Business quote"), f.discovery);
    const exact = "0.000248323814253786912345678901234567891";
    const defaultPriceListId = await prepare("SELECT id FROM price_lists WHERE business_id=? AND is_normal=1", f.business).first("id");
    const settings = { name: "Precision business", currency: "KHR", secondaryCurrency: "USD", secondaryExchangeRate: Number(exact), defaultPriceListId };
    await status(await request("/api/admin/business", f.token, "PUT", { ...settings, secondaryExchangeRateDecimal: exact }), 200);
    await status(await request("/api/admin/business", f.token, "PUT", settings), 200);
    assert.equal((await f.call()).current_rate.exchange_rate_decimal, exact);
    assert.equal((await read(token, "/context")).business.secondary_exchange_rate, exact);
  });

  test("Currency exchange handles both directions, primary currency changes and small decimal rates", async () => {
    const f = await fxFixture("fx-direction"),
      profile = await f.profile("FX reciprocal"),
      token = await start(profile, f.discovery);
    await f.add(0.00025, "KHR", "USD");
    assert.equal(
      (await read(token, "/context")).business.secondary_exchange_rate,
      "4000",
    );
    await prepare(
      "UPDATE businesses SET currency='KHR',secondary_currency='USD',secondary_exchange_rate=0.0002 WHERE id=?",
      f.business,
    ).run();
    assert.equal(
      (await read(token, "/context")).business.secondary_exchange_rate,
      "0.00025",
    );
    await f.add(5000);
    assert.equal(
      (await read(token, "/context")).business.secondary_exchange_rate,
      "0.0002",
    );
    await f.add(1e-9, "KHR", "USD");
    assert.equal(
      (await read(token, "/context")).business.secondary_exchange_rate,
      "0.000000001",
    );
    assert.equal((await f.call()).current_rate.exchange_rate, 1e-9);
  });

  test("Currency exchange snapshots protect existing sales and cashier shifts while new documents use the latest rate", async () => {
    const f = await fxFixture("fx-documents");
    const khr = await status(
      await request(setup + "/payment-types", f.token, "POST", {
        name: "Cash KHR",
        payment_type_group: "Cash",
        currency: "KHR",
      }),
      201,
    );
    const profile = await f.profile("FX snapshots", {
      working_day_enabled: false,
      cashier_shift_enabled: true,
      payment_types: [
        {
          id: f.settings.default_payment_type_id,
          currency: "USD",
          allow_cash_float: false,
        },
        { id: khr.id, currency: "KHR", allow_cash_float: false },
      ],
    });
    const token = await start(profile, f.discovery),
      shift = await write(token, "/cashier-shifts", {});
    assert.equal(shift.exchange_rate, "4000");
    const old = await write(token, "/sales", { lines: [f.line] });
    assert.equal(old.secondary_exchange_rate, "4000");
    await f.add(4100);
    const fresh = await write(token, "/sales", { lines: [f.line] });
    assert.equal(fresh.secondary_exchange_rate, "4100");
    const pay = (sale, amount) =>
      write(
        token,
        "/sales/" + sale.id + "/checkout",
        {
          revision: sale.revision,
          expected_total_minor: sale.total_minor,
          payments: [
            { payment_type_id: khr.id, currency: "KHR", amount_minor: amount },
          ],
        },
        200,
      );
    const paid = await pay(old, old.total_minor * 40);
    await pay(fresh, fresh.total_minor * 41);
    assert.equal(
      (await read(token, "/sales/" + old.id)).secondary_exchange_rate,
      "4000",
    );
    await closeShift(token, shift, await reconciliation(token, shift));
    const next = await write(token, "/cashier-shifts", {});
    assert.equal(next.exchange_rate, "4100");
    const reverse = await write(token, "/sales/" + old.id + "/reverse", {
      reason: "FX snapshot test",
      revision: paid.revision,
    });
    assert.equal(reverse.secondary_exchange_rate, "4000");
  });

  test("Currency exchange administration enforces tenant, role, page and Selling module boundaries", async () => {
    const f = await fxFixture("fx-access"),
      other = await fxFixture("fx-access-other");
    await f.add(4100);
    await other.add(5000);
    const own = await f.call();
    assert.equal(own.currency_exchanges.length, 1);
    assert.equal(own.current_rate.exchange_rate, 4100);
    assert.equal((await other.call()).current_rate.exchange_rate, 5000);
    await f.call("GET", undefined, 401, undefined, null);
    await account(f.business + "-editor", f.business, "editor");
    const editor = (
      await status(
        await request("/api/auth/login", null, "POST", {
          email: emailFor(f.business + "-editor"),
          passwordProof: proofFor(emailFor(f.business + "-editor")),
          authVersion: "client-pbkdf2-sha256-v1",
        }),
        200,
      )
    ).token;
    await f.call("GET", undefined, 403, undefined, editor);
    await f.call(
      "POST",
      { from_currency: "USD", to_currency: "KHR", exchange_rate: 4200 },
      403,
      randomUUID(),
      editor,
    );
    await prepare(
      "UPDATE businesses SET disabled_control_pages_json='[\"currencyExchange\"]' WHERE id=?",
      f.business,
    ).run();
    await f.call("GET", undefined, 403);
    await f.add(4200, "USD", "KHR", 403);
    await prepare(
      "UPDATE businesses SET disabled_control_pages_json='[]',disabled_control_modules_json='[\"selling\"]' WHERE id=?",
      f.business,
    ).run();
    await f.call("GET", undefined, 403);
    await assert.rejects(
      prepare(
        "INSERT INTO currency_exchanges(id,business_id,from_currency,to_currency,exchange_rate,created_by,created_by_name,idempotency_key) VALUES('fx-orphan','missing','USD','KHR',4000,'owner','Owner','fx-orphan')",
      ).run(),
      /FOREIGN KEY/,
    );
  });
}
