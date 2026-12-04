export function businessTypesCases({
  test,
  assert,
  prepare,
  fixture,
  runtime,
  request,
  status,
  randomUUID,
  proofFor,
  version,
  start,
  read,
}) {
  test("POS context exposes current business and selected branch classifications independently", async () => {
    const f = await fixture("business-type-pos-context");
    const profile = await f.profile("Classification context");
    const token = await start(profile, f.discovery);
    const initial = await read(token, "/context");
    assert.equal(initial.business.business_type, "Restaurant");
    assert.equal(initial.business.business_type_group, "food_beverage");
    assert.deepEqual(initial.branch, {
      id: f.branch,
      name: "Sale types",
      business_type: "Restaurant",
      business_type_group: "food_beverage",
    });

    const proxy = await runtime().getWorker("sidebar-test");
    const change = async (action, settings, branch = null) =>
      status(
        await proxy.fetch("http://test/", {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({
            action,
            business: f.business,
            branch,
            settings,
          }),
        }),
        200,
      );
    await change("business-type", { businessType: "Hotel & Accommodation" });
    await change("branches", { businessType: "Spa & Massage" }, f.branch);
    const selected = await read(token, "/context");
    assert.equal(selected.business.id, f.business);
    assert.equal(selected.business.business_type, "Hotel & Accommodation");
    assert.equal(
      selected.business.business_type_group,
      "hospitality_accommodation",
    );
    assert.equal(selected.branch.id, selected.profile.branch_id);
    assert.equal(selected.branch.business_type, "Spa & Massage");
    assert.equal(selected.branch.business_type_group, "health_beauty");
    assert.ok(!Object.hasOwn(selected.profile, "branch_business_type"));

    const defaultBranch = await prepare(
      "SELECT id FROM branches WHERE business_id=? AND is_default=1",
      f.business,
    ).first("id");
    const defaultProfile = await status(
      await request("/api/admin/pos/profiles", f.token, "POST", {
        name: "Default branch classification",
        branch_id: defaultBranch,
        config: f.settings,
      }),
      201,
    );
    const defaultToken = await start(defaultProfile, f.discovery);
    const otherBranchContext = await read(defaultToken, "/context");
    assert.equal(
      otherBranchContext.business.business_type,
      "Hotel & Accommodation",
    );
    assert.equal(otherBranchContext.branch.id, defaultBranch);
    assert.equal(otherBranchContext.branch.business_type, "Restaurant");
    assert.equal(
      otherBranchContext.branch.business_type_group,
      "food_beverage",
    );

    // Classification changes must be visible with the existing token and profile
    // version, rather than waiting for a catalog cache or a new POS session.
    await change("business-type", { businessType: "Wholesale & Distribution" });
    await change("branches", { businessType: "Café & Drinks" }, f.branch);
    const latest = await read(token, "/context");
    assert.equal(latest.business.business_type, "Wholesale & Distribution");
    assert.equal(latest.business.business_type_group, "retail_trade");
    assert.equal(latest.branch.business_type, "Café & Drinks");
    assert.equal(latest.branch.business_type_group, "food_beverage");
    assert.equal(latest.profile.version, selected.profile.version);
    const otherBusiness = await fixture("business-type-pos-context-foreign");
    const attemptedOverride = await read(
      token,
      `/context?branch_id=${otherBusiness.branch}`,
    );
    assert.equal(attemptedOverride.business.id, f.business);
    assert.equal(attemptedOverride.branch.id, f.branch);
    assert.equal(attemptedOverride.branch.business_type, "Café & Drinks");
  });

  test("Super Admin business classifications validate groups, preserve branch independence, and block customer Admin edits", async () => {
    const f = await fixture("business-classification");
    const proxy = await runtime().getWorker("sidebar-test");
    const rpc = async (
      action,
      settings,
      expected = 200,
      branch = null,
      business = f.business,
      actor = "super@example.test",
    ) =>
      status(
        await proxy.fetch("http://test/", {
          method: "POST",
          headers: { "content-type": "application/json" },
          body: JSON.stringify({ action, business, branch, settings, actor }),
        }),
        expected,
      );
    const readBusiness = () =>
      prepare(
        "SELECT business_type,business_type_group FROM businesses WHERE id=?",
        f.business,
      ).first();
    assert.deepEqual(await readBusiness(), {
      business_type: "Restaurant",
      business_type_group: "food_beverage",
    });
    assert.deepEqual(
      await rpc("business-type", { businessType: "Hotel & Accommodation" }),
      {
        businessType: "Hotel & Accommodation",
        businessTypeGroup: "hospitality_accommodation",
      },
    );
    const detail = await rpc("detail");
    assert.equal(detail.business.businessType, "Hotel & Accommodation");
    const initial = (await rpc("branches")).branches;
    assert.ok(initial.every((branch) => branch.businessType === "Restaurant"));
    const defaultBranch = initial.find((branch) => branch.isDefault);
    const afterSpa = await rpc("branches", {
      name: "Spa",
      slug: "spa",
      businessType: "Spa & Massage",
    });
    const spa = afterSpa.branches.find((branch) => branch.slug === "spa");
    assert.equal(spa.businessTypeGroup, "health_beauty");
    const afterDefault = await rpc("branches", {
      name: "Hotel branch",
      slug: "hotel-branch",
    });
    assert.equal(
      afterDefault.branches.find((branch) => branch.slug === "hotel-branch")
        .businessType,
      "Hotel & Accommodation",
    );
    const rename = await rpc("branches", { name: "Spa renamed" }, 200, spa.id);
    assert.equal(
      rename.branches.find((branch) => branch.id === spa.id).businessType,
      "Spa & Massage",
    );
    await rpc(
      "branches",
      { businessType: "Café & Drinks" },
      200,
      defaultBranch.id,
    );
    await rpc(
      "branches",
      { businessType: "Restaurant", businessTypeGroup: "health_beauty" },
      400,
      spa.id,
    );
    await rpc(
      "business-type",
      { businessType: "Restaurant", businessTypeGroup: "other" },
      400,
    );
    await rpc("business-type", { businessType: "Unknown" }, 400);
    await rpc(
      "business-type",
      { businessType: "Other" },
      403,
      null,
      f.business,
      "",
    );
    await rpc(
      "business-type",
      { businessType: "Other" },
      404,
      null,
      "missing_business",
    );
    const foreign = await fixture("business-classification-foreign");
    await rpc("branches", { businessType: "Other" }, 404, foreign.branch);
    assert.equal(
      await prepare(
        "SELECT business_type FROM branches WHERE id=?",
        foreign.branch,
      ).first("business_type"),
      "Restaurant",
    );
    for (const body of [
      { businessType: "Other" },
      { business_type: "Other" },
    ]) {
      await status(
        await request("/api/admin/business", f.token, "PUT", body),
        403,
      );
      await status(
        await request(`/api/admin/branches/${spa.id}`, f.token, "PATCH", body),
        403,
      );
    }
    assert.equal((await readBusiness()).business_type, "Hotel & Accommodation");
    const audit = await prepare(
      "SELECT details_json FROM super_admin_audit_log WHERE business_id=? AND action='business.type_updated'",
      f.business,
    ).first();
    assert.equal(
      JSON.parse(audit.details_json).before.businessType,
      "Restaurant",
    );
  });

  test("Super Admin registration saves selected static type and creates its first branch with the same type", async () => {
    const proxy = await runtime().getWorker("sidebar-test");
    const suffix = randomUUID().replaceAll("-", "").slice(0, 12);
    const email = `business-type-${suffix}@example.test`;
    const settings = {
      businessName: "Café test",
      slug: `cafe-${suffix}`,
      ownerDisplayName: "Cafe owner",
      ownerEmail: email,
      passwordProof: proofFor(email),
      authVersion: version,
      businessType: "Café & Drinks",
      businessTypeGroup: "food_beverage",
    };
    const created = await status(
      await proxy.fetch("http://test/", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ action: "create-business", settings }),
      }),
      200,
    );
    assert.equal(created.business.businessType, "Café & Drinks");
    assert.equal(created.business.businessTypeGroup, "food_beverage");
    const branch = await prepare(
      "SELECT business_type,business_type_group FROM branches WHERE business_id=? AND is_default=1",
      created.business.id,
    ).first();
    assert.deepEqual(branch, {
      business_type: "Café & Drinks",
      business_type_group: "food_beverage",
    });
  });
}
