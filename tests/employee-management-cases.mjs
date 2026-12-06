export function employeeManagementCases({
  test,
  assert,
  prepare,
  request,
  status,
  account,
  adminLogin,
  runtime,
}) {
  test("Employee Management enforces tenant, branch, settings and photo access in D1", async () => {
    const base = "/api/admin/employees";
    const business = "employee-management-test";
    const other = "employee-management-other";
    for (const id of [business, other]) {
      await prepare(
        "INSERT INTO businesses(id,name,slug) VALUES (?,?,?)",
        id,
        id,
        id,
      ).run();
      await account(`${id}-owner`, id, "owner");
    }
    const branchA = await prepare(
      "SELECT id FROM branches WHERE business_id=? AND is_default=1",
      business,
    ).first("id");
    const outsideBranch = await prepare(
      "SELECT id FROM branches WHERE business_id=? AND is_default=1",
      other,
    ).first("id");
    const branchB = "employee-management-branch-b";
    const owner = await adminLogin(`${business}-owner`);
    const outsider = await adminLogin(`${other}-owner`);
    const send = (
      path = "",
      method = "GET",
      body,
      expected = 200,
      token = owner,
    ) =>
      request(base + path, token, method, body).then((response) =>
        status(response, expected),
      );
    const post = (body, expected = 201, token = owner) =>
      send("", "POST", body, expected, token);
    const access = (token) =>
      request("/api/admin/workspace-access", token).then((response) =>
        status(response, 200),
      );

    await prepare(
      "INSERT INTO subscription_plans(id,code,name,features_json,pos_enabled) VALUES (?,?,?,'[\"business\"]',0)",
      business,
      business,
      business,
    ).run();
    await prepare(
      "INSERT INTO business_subscriptions(id,business_id,plan_id,status) VALUES (?,?,?,'active')",
      business,
      business,
      business,
    ).run();
    const allowed = (await access(owner)).accessibleControlPages;
    assert.ok(
      allowed.includes("employeeOverview") &&
        allowed.includes("employees") &&
        allowed.includes("employeeDepartments"),
    );
    assert.ok(!allowed.includes("sellingOverview"));
    assert.equal((await send("/overview")).counts.total, 0);

    const departmentSettings = await send("/settings/departments");
    const addedDepartment = await send(
      "/settings/departments",
      "POST",
      { revision: departmentSettings.revision, name: "Service" },
      201,
    );
    const department = addedDepartment.items[0].id;
    await send(
      "/settings/departments",
      "POST",
      { revision: departmentSettings.revision, name: "Duplicate revision" },
      409,
    );
    await send(
      "/settings/departments",
      "POST",
      { revision: addedDepartment.revision, name: "service" },
      409,
    );

    const single = await post({
      employeeCode: "EMP-A",
      employeeName: "Sok Dara",
      departmentId: department,
      joinDate: "2026-12-04",
      gender: "Female",
      phoneNumber1: "012345678",
      basicSalary: 700.25,
      basicSalaryCurrency: "USD",
      emergencyContacts: [{ name: "Contact", phone: "098765432" }],
    });
    const assigned = await prepare(
      "SELECT branch_id FROM employee_branches WHERE business_id=? AND employee_id=?",
      business,
      single.id,
    ).all();
    assert.deepEqual(assigned.results, [{ branch_id: branchA }]);
    const initialProfile = await send(`/${single.id}`);
    assert.equal(initialProfile.gender, "female");
    assert.equal(initialProfile.allowPosAssignment, false);
    assert.equal(
      initialProfile.primaryBranchId,
      branchA,
      JSON.stringify(initialProfile),
    );
    await post({ employeeCode: "emp-a", employeeName: "Duplicate" }, 409);
    await post(
      {
        employeeCode: "INVALID",
        employeeName: "Invalid gender",
        gender: "unknown",
      },
      400,
    );
    await post(
      {
        employeeCode: "INVALID",
        employeeName: "Invalid date",
        dateOfBirth: "2026-02-30",
      },
      400,
    );
    await post(
      {
        employeeCode: "INVALID",
        employeeName: "Cross business",
        branchIds: [outsideBranch],
      },
      400,
    );
    await post(
      {
        employeeCode: "INVALID",
        employeeName: "Negative salary",
        basicSalary: -700,
      },
      400,
    );
    await post(
      {
        employeeCode: "INVALID",
        employeeName: "Invalid salary precision",
        basicSalary: 700.001,
      },
      400,
    );
    await post(
      {
        employeeCode: "INVALID",
        employeeName: "Changed salary currency",
        basicSalary: 700,
        basicSalaryCurrency: "KHR",
      },
      409,
    );
    await send(
      `/${single.id}`,
      "PATCH",
      { revision: initialProfile.revision, basicSalary: 800 },
      400,
    );
    await send(
      `/${single.id}`,
      "PATCH",
      { revision: initialProfile.revision, allowPosAssignment: "true" },
      400,
    );
    assert.deepEqual(
      await prepare(
        "SELECT basic_salary, basic_salary_currency FROM employee WHERE id=?",
        single.id,
      ).first(),
      {
        basic_salary: 70025,
        basic_salary_currency: "USD",
      },
    );
    assert.doesNotMatch(JSON.stringify(single), /salary/i);
    assert.doesNotMatch(JSON.stringify(await send(`/${single.id}`)), /salary/i);
    assert.doesNotMatch(JSON.stringify(await send()), /salary/i);

    await prepare(
      "INSERT INTO branches(id,business_id,slug,name) VALUES (?,?,'second','Second')",
      branchB,
      business,
    ).run();
    await post(
      {
        employeeCode: "INVALID",
        employeeName: "Missing primary",
        branchIds: [branchA, branchB],
      },
      400,
    );
    const hidden = await post({
      employeeCode: "EMP-B",
      employeeName: "Other branch supervisor",
      branchIds: [branchB],
    });
    assert.equal(
      await prepare(
        "SELECT basic_salary FROM employee WHERE id=?",
        hidden.id,
      ).first("basic_salary"),
      null,
    );
    const sharedDraft = {
      employeeCode: "EMP-AB",
      employeeName: "Shared employee",
      branchIds: [branchA, branchB],
      primaryBranchId: branchB,
      reportsToEmployeeId: hidden.id,
      joinDate: "2026-12-05",
    };
    // Simulate a rollout with the employee schema still on the previous migration.
    await prepare(
      "ALTER TABLE employee RENAME COLUMN basic_salary_currency TO saved_salary_currency",
    ).run();
    let shared;
    try {
      shared = await post(sharedDraft);
      const unavailable = await post(
        { ...sharedDraft, employeeCode: "EMP-SALARY", basicSalary: 0 },
        503,
      );
      assert.equal(unavailable.code, "EMPLOYEE_SALARY_UNAVAILABLE");
      assert.equal(
        await prepare(
          "SELECT id FROM employee WHERE business_id=? AND employee_code='EMP-SALARY'",
          business,
        ).first(),
        null,
      );
    } finally {
      await prepare(
        "ALTER TABLE employee RENAME COLUMN saved_salary_currency TO basic_salary_currency",
      ).run();
    }
    const firstPage = await send(
      "?joinFrom=2026-12-04&joinTo=2026-12-05&sort=joinNewest&page_size=1",
    );
    const secondPage = await send(
      "?joinFrom=2026-12-04&joinTo=2026-12-05&sort=joinNewest&page_size=1&page=2",
    );
    assert.deepEqual(
      [firstPage.total, firstPage.hasMore, firstPage.employees[0].id],
      [2, true, shared.id],
    );
    assert.deepEqual(
      [secondPage.total, secondPage.hasMore, secondPage.employees[0].id],
      [2, false, single.id],
    );
    await send("?joinFrom=2026-02-30", "GET", undefined, 400);
    await send("?joinFrom=2026-12-05&joinTo=2026-12-04", "GET", undefined, 400);
    await send("?sort=other", "GET", undefined, 400);
    await send(
      `/${hidden.id}`,
      "PATCH",
      { revision: hidden.revision, reportsToEmployeeId: shared.id },
      400,
    );
    await send(
      `/${shared.id}`,
      "PATCH",
      { revision: shared.revision, reportsToEmployeeId: shared.id },
      400,
    );
    await send(
      `/${single.id}`,
      "PATCH",
      {
        revision: single.revision,
        status: "separated",
        separationDate: "2026-12-03",
      },
      400,
    );

    const archived = await send(
      `/settings/departments/${department}`,
      "PATCH",
      {
        revision: addedDepartment.revision,
        name: "Guest Service",
        isActive: false,
      },
    );
    assert.equal(archived.items[0].id, department);
    await post(
      {
        employeeCode: "INVALID",
        employeeName: "Inactive option",
        branchIds: [branchA],
        departmentId: department,
      },
      400,
    );
    const separated = await send(`/${single.id}`, "PATCH", {
      revision: single.revision,
      status: "separated",
      separationDate: "2026-12-10",
      separationNote: "Moved",
    });
    assert.equal((await send(`/${single.id}`)).departmentId, department);
    await send(
      `/${single.id}`,
      "PATCH",
      { revision: single.revision, status: "active" },
      409,
    );
    await send(`/${single.id}`, "PATCH", {
      revision: separated.revision,
      status: "inactive",
    });
    assert.equal((await send(`/${single.id}`)).separationDate, null);
    assert.equal((await send(`/${single.id}`)).separationNote, null);
    assert.deepEqual(
      (
        await send(`?status=inactive&q=emp-a&departmentId=${department}`)
      ).employees.map((row) => row.id),
      [single.id],
    );

    const managerId = `${business}-manager`;
    const editorId = `${business}-editor`;
    await account(managerId, business, "manager");
    await account(editorId, business, "editor");
    await prepare(
      "UPDATE memberships SET branch_access_restricted=1 WHERE business_id=? AND user_id=?",
      business,
      managerId,
    ).run();
    await prepare(
      "INSERT INTO user_branch_grants(business_id,user_id,branch_id) VALUES (?,?,?)",
      business,
      managerId,
      branchA,
    ).run();
    const manager = await adminLogin(managerId);
    const editor = await adminLogin(editorId);
    assert.ok(
      (await access(manager)).accessibleControlPages.includes("employees"),
    );
    assert.ok(
      !(await access(manager)).accessibleControlPages.includes(
        "employeeDepartments",
      ),
    );
    await send("/settings/departments", "GET", undefined, 403, manager);
    await send("", "GET", undefined, 403, editor);
    await send(`/${shared.id}`, "GET", undefined, 404, outsider);
    await send(`?branchId=${branchB}`, "GET", undefined, 404, manager);
    const restricted = await send(
      `/${shared.id}`,
      "GET",
      undefined,
      200,
      manager,
    );
    assert.equal(restricted.canEdit, false);
    assert.deepEqual(restricted.branchIds, [branchA]);
    assert.equal(restricted.primaryBranchId, null);
    assert.equal(restricted.reportsTo, null);
    await send(
      `/${shared.id}?revision=${shared.revision}`,
      "DELETE",
      undefined,
      403,
      manager,
    );
    await send(
      `/${shared.id}?revision=${shared.revision}`,
      "DELETE",
      undefined,
      404,
      outsider,
    );
    const linked = await send(
      `/${hidden.id}?revision=${hidden.revision}`,
      "DELETE",
      undefined,
      409,
    );
    assert.equal(linked.code, "EMPLOYEE_HAS_REPORTS");
    await send(
      `/${shared.id}`,
      "PATCH",
      { revision: shared.revision, branchIds: [branchA] },
      403,
      manager,
    );
    const editable = await send(
      `/${single.id}`,
      "GET",
      undefined,
      200,
      manager,
    );
    assert.equal(editable.canEdit, true);
    await send(
      `/${single.id}`,
      "PATCH",
      { revision: editable.revision, branchIds: [branchB] },
      400,
      manager,
    );
    await send(
      `/${single.id}`,
      "PATCH",
      { revision: editable.revision, note: "Updated by branch manager" },
      200,
      manager,
    );
    const managerList = await send("", "GET", undefined, 200, manager);
    assert.equal(managerList.total, 2);
    const managerRows = managerList.employees;
    assert.deepEqual(
      managerRows.map((row) => row.id).sort(),
      [single.id, shared.id].sort(),
    );
    assert.equal(managerRows.find((row) => row.id === single.id).canEdit, true);
    assert.equal(
      managerRows.find((row) => row.id === shared.id).canEdit,
      false,
    );
    assert.ok((await send()).employees.every((row) => row.canEdit));

    const salaryPath = `/${single.id}/basic-salary`;
    const currentSalary = await send(salaryPath);
    assert.deepEqual(currentSalary, {
      amountMinor: 70025,
      currency: "USD",
      revision: 0,
      changes: [],
    });
    const salaryChange = {
      basicSalary: 750.25,
      currency: "USD",
      revision: 0,
      note: "Annual review",
    };
    await send(salaryPath, "GET", undefined, 403, manager);
    await send(salaryPath, "GET", undefined, 404, outsider);
    await send(salaryPath, "PATCH", salaryChange, 403, manager);
    await send(
      salaryPath,
      "PATCH",
      { ...salaryChange, basicSalary: 750.255 },
      400,
    );
    const firstSalary = await send(salaryPath, "PATCH", salaryChange);
    await send(salaryPath, "PATCH", salaryChange, 409);
    assert.equal(firstSalary.amountMinor, 75025);
    assert.equal(firstSalary.changes[0].previousAmountMinor, 70025);
    assert.equal(firstSalary.changes[0].changedByUserId, `${business}-owner`);
    assert.equal(firstSalary.changes[0].note, "Annual review");
    assert.ok(Date.parse(firstSalary.changes[0].changedAt));
    const latestSalary = await send(salaryPath, "PATCH", {
      ...salaryChange,
      revision: 1,
      basicSalary: 800,
      note: "",
    });
    assert.deepEqual(await send(salaryPath), latestSalary);
    assert.deepEqual(
      latestSalary.changes.map((change) => change.amountMinor),
      [80000, 75025],
    );
    const storedLog = await prepare(
      "SELECT employee_log_json FROM employee WHERE id=?",
      single.id,
    ).first("employee_log_json");
    assert.deepEqual(
      JSON.parse(storedLog).basicSalaryChanges,
      [...latestSalary.changes].reverse(),
    );
    assert.doesNotMatch(JSON.stringify(await send(`/${single.id}`)), /salary/i);

    const ownedSummary = await send("/overview");
    assert.deepEqual(ownedSummary.counts, {
      total: 3,
      active: 2,
      inactive: 1,
      separated: 0,
    });
    assert.deepEqual(
      new Map(ownedSummary.byBranch.map((row) => [row.id, row.count])),
      new Map([
        [branchA, 2],
        [branchB, 2],
      ]),
    );
    const scopedSummary = await send(
      "/overview",
      "GET",
      undefined,
      200,
      manager,
    );
    assert.equal(scopedSummary.counts.total, 2);
    assert.deepEqual(scopedSummary.byBranch, [{ id: branchA, count: 2 }]);
    assert.equal((await send(`/overview?branchId=${branchB}`)).counts.total, 2);

    const photo = `/${shared.id}/photo`;
    const image = Buffer.from(
      "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+apewAAAAASUVORK5CYII=",
      "base64",
    );
    const upload = async (token) =>
      runtime().dispatchFetch(
        `http://localhost${base}${photo}?revision=${shared.revision}`,
        {
          method: "PUT",
          headers: {
            authorization: `Bearer ${token}`,
            "content-type": "image/png",
          },
          body: image,
        },
      );
    await status(await upload(manager), 403);
    const uploaded = await status(await upload(owner), 200);
    const downloaded = await request(base + photo, manager);
    assert.equal(downloaded.status, 200);
    assert.match(downloaded.headers.get("cache-control"), /private, no-store/);
    assert.deepEqual(Buffer.from(await downloaded.arrayBuffer()), image);
    const directoryWithPhoto = await send("", "GET", undefined, 200, manager);
    assert.equal(
      directoryWithPhoto.employees.find((row) => row.id === shared.id)
        ?.hasPhoto,
      true,
    );
    assert.equal(
      directoryWithPhoto.employees.find((row) => row.id === single.id)
        ?.hasPhoto,
      false,
    );
    assert.equal(
      "photoId" in
        directoryWithPhoto.employees.find((row) => row.id === shared.id),
      false,
    );
    await send(photo, "GET", undefined, 404, outsider);
    assert.equal((await request(base + photo, null)).status, 401);
    const photoId = await prepare(
      "SELECT photo_id FROM employee WHERE id=?",
      shared.id,
    ).first("photo_id");
    assert.equal((await request(`/media/${photoId}`, null)).status, 404);

    const transferred = await send(`/${shared.id}`, "PATCH", {
      revision: uploaded.revision,
      branchIds: [branchB],
    });
    await send(`/${shared.id}`, "GET", undefined, 404, manager);
    assert.deepEqual((await send(`/${shared.id}`)).branchIds, [branchB]);
    await prepare(
      "UPDATE branches SET is_active=0 WHERE business_id=? AND id=?",
      business,
      branchB,
    ).run();
    const retained = await send(`/${shared.id}`, "PATCH", {
      revision: transferred.revision,
      note: "Retained the inactive branch",
    });
    await post(
      {
        employeeCode: "INVALID",
        employeeName: "Inactive branch",
        branchIds: [branchB],
      },
      400,
    );
    await prepare(
      "DELETE FROM user_branch_grants WHERE business_id=? AND user_id=?",
      business,
      managerId,
    ).run();
    await send(`/${single.id}`, "GET", undefined, 404, manager);
    assert.equal(
      (await send("/overview", "GET", undefined, 200, manager)).counts.total,
      0,
    );
    await send(
      `/${shared.id}?revision=${transferred.revision}`,
      "DELETE",
      undefined,
      409,
    );
    assert.deepEqual(
      await send(`/${shared.id}?revision=${retained.revision}`, "DELETE"),
      { deleted: true },
    );
    await send(`/${shared.id}`, "GET", undefined, 404);
    assert.equal(
      await prepare(
        "SELECT COUNT(*) AS count FROM employee_branches WHERE employee_id=?",
        shared.id,
      ).first("count"),
      0,
    );
    const employeePhotos = await runtime().getR2Bucket("SALE_ATTACHMENTS");
    assert.equal(
      await employeePhotos.get(
        `employee-photos/${business}/${shared.id}/${photoId}`,
      ),
      null,
    );

    await prepare(
      "UPDATE business_subscriptions SET current_period_end_at='2000-01-01T00:00:00Z' WHERE business_id=?",
      business,
    ).run();
    await send();
    await send(
      `/${hidden.id}?revision=${hidden.revision}`,
      "DELETE",
      undefined,
      402,
    );
    await post(
      {
        employeeCode: "INVALID",
        employeeName: "Read only",
        branchIds: [branchA],
      },
      402,
    );
    await prepare(
      "UPDATE businesses SET disabled_control_modules_json='[\"employees\"]' WHERE id=?",
      business,
    ).run();
    assert.ok(
      !(await access(owner)).accessibleControlPages.includes(
        "employeeOverview",
      ),
    );
    await send("/overview", "GET", undefined, 403);
    await send(photo, "GET", undefined, 403);
    await prepare(
      "UPDATE businesses SET disabled_control_modules_json='[]' WHERE id=?",
      business,
    ).run();
    await prepare(
      "UPDATE subscription_plans SET features_json='[\"catalog\"]' WHERE id=?",
      business,
    ).run();
    await send("/overview", "GET", undefined, 403);
  });
}
