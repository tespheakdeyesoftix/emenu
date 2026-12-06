export function spaCommissionCases({
  test,
  assert,
  prepare,
  request,
  status,
  account,
  adminLogin,
}) {
  test("Spa commission rates are owner-managed, branch-specific, and currency-safe in D1", async () => {
    const spa = "commission-spa";
    const otherSpa = "commission-other-spa";
    const restaurant = "commission-restaurant";
    const secondary = "commission-secondary";
    const category = "employeeSpaCommissionRates";
    const endpoint = "/api/admin/employees/settings/spa-commission-rates";
    for (const [id, businessType, group, currency, posEnabled] of [
      [spa, "Spa & Massage", "health_beauty", "USD", 0],
      [otherSpa, "Spa & Massage", "health_beauty", "KHR", 1],
      [restaurant, "Restaurant", "food_beverage", "USD", 1],
    ]) {
      await prepare(
        "INSERT INTO businesses(id,name,slug,business_type,business_type_group,currency) VALUES (?,?,?,?,?,?)",
        id,
        id,
        id,
        businessType,
        group,
        currency,
      ).run();
      await prepare(
        "INSERT INTO subscription_plans(id,code,name,features_json,pos_enabled) VALUES (?,?,?,'[\"business\"]',?)",
        id,
        id,
        id,
        posEnabled,
      ).run();
      await prepare(
        "INSERT INTO business_subscriptions(id,business_id,plan_id,status) VALUES (?,?,?,'active')",
        id,
        id,
        id,
      ).run();
      await account(`${id}-owner`, id, "owner");
    }
    await account(`${spa}-manager`, spa, "manager");
    const primary = await prepare(
      "SELECT id FROM branches WHERE business_id=? AND is_default=1",
      spa,
    ).first("id");
    const foreign = await prepare(
      "SELECT id FROM branches WHERE business_id=? AND is_default=1",
      otherSpa,
    ).first("id");
    const owner = await adminLogin(`${spa}-owner`);
    const manager = await adminLogin(`${spa}-manager`);
    const foreignOwner = await adminLogin(`${otherSpa}-owner`);
    const restaurantOwner = await adminLogin(`${restaurant}-owner`);
    const send = async (token, path, method = "GET", body, expected = 200) =>
      status(await request(path, token, method, body), expected);
    const pages = async (token) =>
      (await send(token, "/api/admin/workspace-access")).accessibleControlPages;
    assert.ok((await pages(owner)).includes(category));
    assert.ok(!(await pages(manager)).includes(category));
    assert.ok(!(await pages(restaurantOwner)).includes(category));
    await send(manager, endpoint, "GET", undefined, 403);
    await send(manager, endpoint, "PUT", {}, 403);
    await send(restaurantOwner, endpoint, "GET", undefined, 403);
    await send(
      foreignOwner,
      `${endpoint}?branchId=${primary}`,
      "GET",
      undefined,
      404,
    );
    await send(owner, `${endpoint}?branchId=${foreign}`, "PUT", {}, 404);

    const primaryPath = `${endpoint}?branchId=${primary}`;
    const initial = await send(owner, endpoint);
    assert.equal(initial.branchId, primary);
    assert.equal(initial.currency, "USD");
    assert.deepEqual(initial.standard_rates, []);
    assert.deepEqual(initial.overtime_rates, []);
    const standard = [{ label: "Massage", duration_min: 90, rate_minor: 825 }];
    const overtime = [{ label: "Overtime", duration_min: 30, rate_minor: 300 }];
    const payload = {
      currency: initial.currency,
      revision: initial.revision,
      standard_rates: standard,
      overtime_rates: overtime,
    };
    for (const invalid of [
      { label: " " },
      { duration_min: 0 },
      { duration_min: 30.5 },
      { rate_minor: -1 },
      { rate_minor: 825.5 },
    ]) {
      await send(
        owner,
        endpoint,
        "PUT",
        { ...payload, standard_rates: [{ ...standard[0], ...invalid }] },
        400,
      );
    }
    assert.equal((await send(owner, endpoint)).revision, initial.revision);

    const saved = await send(owner, endpoint, "PUT", payload);
    assert.deepEqual(saved.standard_rates, standard);
    assert.deepEqual(saved.overtime_rates, overtime);
    assert.notEqual(saved.revision, initial.revision);
    const stored = await prepare(
      "SELECT spa_commission_settings_json FROM branches WHERE id=?",
      primary,
    ).first("spa_commission_settings_json");
    assert.deepEqual(JSON.parse(stored), {
      currency: "USD",
      standard_rates: standard,
      overtime_rates: overtime,
    });
    await send(
      owner,
      primaryPath,
      "PUT",
      { ...payload, standard_rates: [] },
      409,
    );

    await prepare(
      "INSERT INTO branches(id,business_id,slug,name) VALUES (?,?,'second','Second')",
      secondary,
      spa,
    ).run();
    const secondaryPath = `${endpoint}?branchId=${secondary}`;
    await send(owner, endpoint, "GET", undefined, 400);
    const secondarySettings = await send(owner, secondaryPath);
    assert.deepEqual(secondarySettings.standard_rates, []);
    const savedSecondary = await send(owner, secondaryPath, "PUT", {
      ...payload,
      revision: secondarySettings.revision,
      standard_rates: [
        { label: "Second only", duration_min: 60, rate_minor: 500 },
      ],
      overtime_rates: [],
    });
    assert.deepEqual(await send(owner, primaryPath), saved);
    assert.deepEqual(await send(owner, secondaryPath), savedSecondary);
    await prepare(
      "UPDATE branches SET is_active=0 WHERE id=?",
      secondary,
    ).run();
    await send(owner, secondaryPath, "GET", undefined, 404);
    assert.deepEqual(await send(owner, endpoint), saved);

    await prepare("UPDATE businesses SET currency='KHR' WHERE id=?", spa).run();
    assert.equal((await send(owner, primaryPath)).currency, "USD");
    const converted = await send(foreignOwner, endpoint);
    assert.equal(converted.branchId, foreign);
    assert.equal(converted.currency, "KHR");
    const khrPayload = {
      currency: "KHR",
      revision: converted.revision,
      standard_rates: [],
      overtime_rates: [
        { label: "Riel rate", duration_min: 45, rate_minor: 16000 },
      ],
    };
    await send(
      foreignOwner,
      endpoint,
      "PUT",
      {
        ...khrPayload,
        overtime_rates: [
          { ...khrPayload.overtime_rates[0], rate_minor: 16000.5 },
        ],
      },
      400,
    );
    assert.deepEqual(
      (await send(foreignOwner, endpoint, "PUT", khrPayload)).overtime_rates,
      khrPayload.overtime_rates,
    );

    await prepare(
      "UPDATE branches SET pos_feature_setting='{\"booking\":false}',enable_submit_order=0 WHERE id=?",
      foreign,
    ).run();
    const detail = await send(foreignOwner, `/api/admin/branches/${foreign}`);
    assert.equal(detail.branch.businessType, "Spa & Massage");
    assert.equal(detail.branch.enableSubmitOrder, 0);
    assert.deepEqual(detail.pos_features, {
      booking: false,
      online_order: true,
      customer_display: true,
      manage: true,
    });
    assert.equal(
      (await send(owner, `/api/admin/branches/${primary}`)).pos_features,
      undefined,
    );
    await send(owner, `/api/admin/branches/${foreign}`, "GET", undefined, 404);

    await prepare(
      "UPDATE businesses SET disabled_control_pages_json=? WHERE id=?",
      JSON.stringify([category]),
      spa,
    ).run();
    assert.ok(!(await pages(owner)).includes(category));
    await send(owner, primaryPath, "GET", undefined, 403);
    await prepare(
      "UPDATE businesses SET disabled_control_pages_json='[]',disabled_control_modules_json='[\"employees\"]' WHERE id=?",
      spa,
    ).run();
    await send(owner, primaryPath, "GET", undefined, 403);
    await prepare(
      "UPDATE businesses SET disabled_control_modules_json='[]' WHERE id=?",
      spa,
    ).run();
    await prepare(
      "UPDATE business_subscriptions SET current_period_end_at='2000-01-01T00:00:00Z' WHERE business_id=?",
      spa,
    ).run();
    assert.deepEqual(await send(owner, primaryPath), saved);
    await send(
      owner,
      primaryPath,
      "PUT",
      { ...saved, overtime_rates: [] },
      402,
    );
  });
}
