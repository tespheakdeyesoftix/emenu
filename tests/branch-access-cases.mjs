export function branchAccessCases({
  test,
  assert,
  prepare,
  fixture,
  request,
  status,
  setup,
  account,
  emailFor,
  proofFor,
  version,
  start,
  write,
  randomUUID,
}) {
  test("Branch access restricts admin and native data, detail IDs, report caches and user defaults", async () => {
    const f = await fixture("branch-access-api");
    const branchB = await prepare(
      "SELECT id FROM branches WHERE business_id=? AND is_default=1",
      f.business,
    ).first("id");
    const profileA = await f.profile("Allowed branch register");
    const profileB = await status(
      await request(setup + "/profiles", f.token, "POST", {
        name: "Other branch register",
        branch_id: branchB,
        config: f.settings,
      }),
      201,
    );
    const nativeA = await start(profileA, f.discovery),
      nativeB = await start(profileB, f.discovery);
    const saleA = await write(nativeA, "/sales", { lines: [f.line] }),
      saleB = await write(nativeB, "/sales", {
        lines: [{ ...f.line, quantity: 7 }],
      });
    const bookingA = "BK-AABB001122334455",
      bookingB = "BK-BBCC001122334455";
    for (const [suffix, branch, sale, booking] of [
      ["a", f.branch, saleA.id, bookingA],
      ["b", branchB, saleB.id, bookingB],
    ]) {
      await prepare(
        `INSERT INTO bookings(id,business_id,branch_id,submission_id,request_hash,arrival_date,arrival_time,arrival_at,timezone,
        pax,guest_name,guest_phone,preference,preference_text,note,terms_version,terms_text,status,sale_id)
        VALUES(?,?,?,?,?,'2026-12-04','12:00','2026-12-04T05:00:00Z','Asia/Phnom_Penh',2,'Guest','012345678','','','','1','','checked_in',?)`,
        booking,
        f.business,
        branch,
        randomUUID(),
        "hash",
        sale,
      ).run();
      await prepare(
        "INSERT INTO table_groups(id,business_id,branch_id,name) VALUES(?,?,?,'Area')",
        f.business + "-g-" + suffix,
        f.business,
        branch,
      ).run();
      await prepare(
        "INSERT INTO restaurant_tables(id,business_id,branch_id,group_id,code,label,public_token) VALUES(?,?,?,?,?,'Table',?)",
        f.business + "-t-" + suffix,
        f.business,
        branch,
        f.business + "-g-" + suffix,
        suffix,
        randomUUID(),
      ).run();
      await prepare(
        `INSERT INTO orders(id,business_id,branch_id,table_id,posting_date,total_quantity,total_amount,currency,submission_id,submission_hash,order_number)
        VALUES(?,?,?,?,'2026-12-04',1,10,'USD',?,'hash',?)`,
        f.business + "-o-" + suffix,
        f.business,
        branch,
        f.business + "-t-" + suffix,
        randomUUID(),
        "261204-00" + (suffix === "a" ? "1" : "2"),
      ).run();
    }
    const manager = f.business + "-manager";
    await account(manager, f.business, "manager");
    await prepare(
      "UPDATE memberships SET branch_access_restricted=1 WHERE business_id=? AND user_id=?",
      f.business,
      manager,
    ).run();
    await prepare(
      "INSERT INTO user_branch_grants(business_id,user_id,branch_id) VALUES(?,?,?)",
      f.business,
      manager,
      f.branch,
    ).run();
    const admin = (
      await status(
        await request("/api/auth/login", null, "POST", {
          email: emailFor(manager),
          passwordProof: proofFor(emailFor(manager)),
          authVersion: version,
        }),
        200,
      )
    ).token;
    const get = async (path, expected = 200, who = admin) => {
      const response = await request(path, who);
      assert.equal(
        response.status,
        expected,
        path + " " + (await response.clone().text()),
      );
      return status(response, expected);
    };
    // Warm unrestricted report and directory entries before the restricted read.
    await get(setup + "/sales/filter-options", 200, f.token);
    await get(setup + "/dashboard", 200, f.token);
    await get(setup + "/table-plan", 200, f.token);
    const ownerRows = await get(setup + "/sales", 200, f.token);
    assert.ok(ownerRows.sales.some((row) => row.id === saleB.id));
    assert.equal((await get(setup + "/sales?branch_id=" + branchB, 200, f.token)).total, 1);
    const branchSelection = await get("/api/admin/workspace-branch");
    assert.deepEqual(
      branchSelection.branches.map((branch) => branch.id),
      [f.branch],
    );
    assert.equal(branchSelection.defaultBranchId, f.branch);
    assert.equal(
      (await get("/api/admin/workspace")).branchSelection.defaultBranchId,
      f.branch,
    );
    await status(
      await request("/api/admin/workspace-branch", admin, "PATCH", {
        branchId: branchB,
      }),
      400,
    );
    await status(
      await request("/api/admin/workspace-branch", admin, "PATCH", {
        branchId: f.branch,
      }),
      200,
    );
    const rows = await get(setup + "/sales");
    const allBranches = await get(setup + "/sales?branch_id=");
    assert.deepEqual(allBranches.sales.map(row => row.id), [saleA.id]);
    assert.equal(allBranches.total, 1);
    assert.equal(rows.total, 1);
    assert.deepEqual(
      rows.sales.map((row) => row.id),
      [saleA.id],
    );
    const inaccessibleBranch = await get(setup + "/sales?branch_id=" + branchB);
    assert.deepEqual(inaccessibleBranch.sales, []);
    assert.equal(inaccessibleBranch.total, 0);
    await get(setup + "/sales/" + saleB.id, 404);
    await get(setup + "/sales/" + saleB.id + "/form", 404);
    await status(await request(setup + "/sales/" + saleB.id + "/cancel", admin, "POST", { revision: saleB.revision }, randomUUID()), 404);
    await get(setup + "/sales/" + saleA.id);
    for (const path of [
      "/api/admin/branches",
      setup + "/profile-options",
      setup + "/sales/form-options",
    ]) {
      const result = await get(path);
      assert.deepEqual(
        result.branches.map((branch) => branch.id),
        [f.branch],
        path,
      );
    }
    const options = await get(setup + "/sales/filter-options");
    assert.deepEqual(
      options.branches.map((branch) => branch.id),
      [f.branch],
    );
    const floor = await get(setup + "/table-plan");
    assert.deepEqual(
      floor.branches.map((branch) => branch.id),
      [f.branch],
    );
    const dashboard = await get(setup + "/dashboard");
    assert.deepEqual(
      dashboard.options.branches.map((branch) => branch.id),
      [f.branch],
    );
    for (const path of [
      "/reports/sale-transaction?from=2026-12-04&to=2026-12-04",
      "/working-days",
      "/cashier-shifts",
      "/cashier-shift-overview/shifts",
      "/cashier-shift-overview/shift-picker?q=register&page_size=20",
    ])
      await get(setup + path);
    const bookingReport =
      "/api/admin/bookings/workspace/reports?from=2026-12-04&to=2026-12-04";
    await get(bookingReport, 200, f.token);
    const booked = await get(bookingReport);
    assert.equal(
      booked.report.reduce((sum, row) => sum + row.bookings, 0),
      1,
    );
    const transactions = await get(
      "/api/admin/bookings/workspace/reports/transactions?from=2026-12-04&to=2026-12-04",
    );
    assert.deepEqual(
      transactions.report.map((row) => row.id),
      [bookingA],
    );
    await get("/api/admin/bookings/workspace/" + bookingA);
    await get("/api/admin/bookings/workspace/" + bookingB, 404);
    await get("/api/admin/orders?from=2026-12-04&to=2026-12-04", 200, f.token);
    const orders = await get("/api/admin/orders?from=2026-12-04&to=2026-12-04");
    assert.deepEqual(
      orders.orders.map((row) => row.id),
      [f.business + "-o-a"],
    );
    await get("/api/admin/orders/" + f.business + "-o-b", 404);
    await status(
      await request(
        "/api/admin/orders/" + f.business + "-o-b",
        admin,
        "PATCH",
        { status: "accepted" },
      ),
      404,
    );
    assert.equal(
      await prepare(
        "SELECT status FROM orders WHERE id=?",
        f.business + "-o-b",
      ).first("status"),
      "submitted",
    );
    const nativeDiscovery = (
      await status(
        await request("/api/integrations/pos/v1/auth/login", null, "POST", {
          business_slug: f.business,
          email: emailFor(manager),
          password_proof: proofFor(emailFor(manager)),
          auth_version: version,
        }),
        200,
      )
    ).token;
    const nativeProfiles = await get(
      "/api/integrations/pos/v1/profiles",
      200,
      nativeDiscovery,
    );
    assert.deepEqual(
      nativeProfiles.profiles.map((profile) => profile.id),
      [profileA.id],
    );
    await status(
      await request(
        "/api/integrations/pos/v1/sessions",
        nativeDiscovery,
        "POST",
        { profile_id: profileB.id },
        randomUUID(),
      ),
      404,
    );
    const nativeAllowed = await status(
      await request(
        "/api/integrations/pos/v1/sessions",
        nativeDiscovery,
        "POST",
        { profile_id: profileA.id },
        randomUUID(),
      ),
      201,
    );
    await get("/api/integrations/pos/v1/context", 200, nativeAllowed.token);
    // Changing grants is effective for existing sessions and switches cache scopes.
    await prepare(
      "UPDATE user_branch_grants SET branch_id=? WHERE business_id=? AND user_id=?",
      branchB,
      f.business,
      manager,
    ).run();
    await get("/api/integrations/pos/v1/context", 403, nativeAllowed.token);
    const changed = await get(setup + "/sales");
    assert.deepEqual(
      changed.sales.map((row) => row.id),
      [saleB.id],
    );
    assert.equal(
      (await get("/api/admin/workspace-branch")).defaultBranchId,
      branchB,
    );
    await get(setup + "/sales/" + saleA.id, 404);
    assert.deepEqual(
      (await get(setup + "/sales/filter-options")).branches.map(
        (branch) => branch.id,
      ),
      [branchB],
    );
    await get(setup + "/dashboard");
    // Owners cannot save an empty set or another tenant's branch for a user.
    const listed = await get("/api/admin/users", 200, f.token);
    const user = listed.users.find((row) => row.id === manager);
    const body = {
      name: user.name,
      role: user.role,
      username: user.username,
      permissions: user.permissions,
      profile_ids: user.profile_ids,
    };
    await status(
      await request("/api/admin/users/" + manager, f.token, "PATCH", {
        ...body,
        branch_ids: [],
      }),
      400,
    );
    const foreign = await fixture("branch-access-foreign");
    await status(
      await request("/api/admin/users/" + manager, f.token, "PATCH", {
        ...body,
        branch_ids: [foreign.branch],
      }),
      400,
    );
    await status(
      await request("/api/admin/users/" + manager, f.token, "PATCH", {
        ...body,
        branch_ids: [f.branch],
      }),
      200,
    );
    assert.deepEqual(
      (await get(setup + "/sales")).sales.map((row) => row.id),
      [saleA.id],
    );
    await status(
      await request("/api/admin/users/" + manager, admin, "PATCH", {
        ...body,
        branch_ids: [branchB],
      }),
      403,
    );
    await write(nativeAllowed.token, "/sales", { lines: [f.line] });

    const homePath = "/api/admin/workspace-home?branchId=";
    const homeResponse = await request(homePath + f.branch, admin);
    assert.match(homeResponse.headers.get("cache-control"), /\bno-store\b/);
    const home = await status(homeResponse, 200);
    assert.equal(home.branchId, f.branch);
    assert.match(home.businessDate, /^\d{4}-\d{2}-\d{2}$/);
    await get(homePath + branchB, 404);
    await get(homePath + foreign.branch, 404, f.token);

    const date = home.businessDate;
    await prepare("UPDATE bookings SET arrival_date=?,arrival_at=? WHERE id=?", date, `${date}T05:00:00Z`, bookingA).run();
    const todaysWork = await get(homePath + f.branch);
    const submitted = await get(`/api/admin/orders?branchId=${f.branch}&status=submitted`);
    const pending = await get(`${setup}/sales?scope=pending&branch_id=${f.branch}`);
    const bookingList = await get(`/api/admin/bookings/workspace?branchId=${f.branch}&from=${date}&to=${date}&metric=expected&includeTotal=1`);
    assert.deepEqual(todaysWork.counts, {
      ordersToAccept: submitted.orders.length,
      todaysBookings: bookingList.total,
      pendingSales: pending.total,
    });
    assert.equal(todaysWork.counts.todaysBookings, 1);
    assert.equal(todaysWork.activity, undefined);
    const activityPath = homePath + f.branch + "&includeActivity=1";
    const withActivity = await get(activityPath);
    assert.deepEqual(withActivity.counts, todaysWork.counts);
    assert.deepEqual(
      withActivity.activity.ordersToAccept.map((row) => row.id),
      submitted.orders.map((row) => row.id),
    );
    assert.deepEqual(
      withActivity.activity.pendingSales.map((row) => row.id).sort(),
      pending.sales.map((row) => row.id).sort(),
    );
    assert.deepEqual(withActivity.activity.todaysBookings.map((row) => [row.id, row.date]), [[bookingA, date]]);
    await get(homePath + branchB + "&includeActivity=1", 404);
    await prepare("UPDATE bookings SET status='cancelled' WHERE id=?", bookingA).run();
    const afterCancel = await get(activityPath);
    assert.equal(afterCancel.counts.todaysBookings, 0);
    assert.deepEqual(afterCancel.activity.todaysBookings, []);
    await prepare("UPDATE businesses SET disabled_control_pages_json=? WHERE id=?", JSON.stringify(["orders", "bookings", "pendingSales"]), f.business).run();
    const withoutAccess = await get(activityPath);
    assert.deepEqual(withoutAccess.counts, {});
    assert.deepEqual(withoutAccess.activity, {});
  });
}
