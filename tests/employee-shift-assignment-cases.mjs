export function employeeShiftAssignmentCases({
  test,
  assert,
  prepare,
  request,
  status,
  account,
  adminLogin,
}) {
  test("Employee shift assignments drive weekday attendance and protect branch and history boundaries", async () => {
    const business = "employee-assignment-fixture";
    const foreign = "employee-assignment-foreign";
    const second = "employee-assignment-second";
    for (const id of [business, foreign]) {
      await prepare(
        "INSERT INTO businesses(id,name,slug,timezone) VALUES (?,?,?,'Asia/Bangkok')",
        id,
        id,
        id,
      ).run();
      await prepare(
        "INSERT INTO subscription_plans(id,code,name,features_json,pos_enabled) VALUES (?,?,?,'[\"business\"]',0)",
        id,
        id,
        id,
      ).run();
      await prepare(
        "INSERT INTO business_subscriptions(id,business_id,plan_id,status) VALUES (?,?,?,'active')",
        id,
        id,
        id,
      ).run();
      await account(`${id}-owner`, id, "owner");
    }
    const primary = await prepare(
      "SELECT id FROM branches WHERE business_id=? AND is_default=1",
      business,
    ).first("id");
    const owner = await adminLogin(`${business}-owner`);
    const outsider = await adminLogin(`${foreign}-owner`);
    const root = "/attendance/shift-assignments";
    const send = async (
      path,
      method = "GET",
      body,
      expected = 200,
      token = owner,
    ) =>
      status(
        await request(`/api/admin/employees${path}`, token, method, body),
        expected,
      );
    const specific = (id = "", branch = primary) =>
      `${root}${id}?branchId=${branch}`;
    const shift = async (branch, name) => {
      const endpoint = `/settings/shifts?branchId=${branch}`;
      const { revision } = await send(endpoint);
      const updated = await send(
        endpoint,
        "POST",
        {
          revision,
          name,
          startTime: "09:00",
          endTime: "14:00",
          endsNextDay: false,
          isActive: true,
        },
        201,
      );
      return updated.items.find((item) => item.name === name).id;
    };
    const morning = await shift(primary, "Morning");
    const evening = await shift(primary, "Evening");
    const first = await send(
      "",
      "POST",
      { employeeName: "A Person", employeeCode: "A1" },
      201,
    );
    const other = await send(
      "",
      "POST",
      { employeeName: "B Person", employeeCode: "B1" },
      201,
    );
    const monday = "2026-11-23";
    const tuesday = "2026-11-24";
    const nextMonday = "2026-11-30";
    const grid = async (workDate, branchId = primary, extra = {}) =>
      send(
        `/attendance?${new URLSearchParams({ workDate, branchId, punches: "0", ...extra })}`,
      );
    const firstSchedule = {
      employeeId: first.id,
      shiftIds: [morning, evening],
      weekdays: ["mon"],
      effectiveFrom: monday,
      effectiveTo: nextMonday,
    };
    await send(root, "POST", firstSchedule, 201);
    await send(root, "POST", { ...firstSchedule, weekdays: [] }, 400);
    await send(
      root,
      "POST",
      { ...firstSchedule, effectiveTo: "2026-11-22" },
      400,
    );
    await send(root, "POST", firstSchedule, 409);
    await send(
      root,
      "POST",
      { ...firstSchedule, weekdays: ["tue"], shiftIds: [morning] },
      201,
    );
    await send(
      root,
      "POST",
      {
        employeeId: other.id,
        weekdays: ["mon"],
        shiftIds: [evening],
        effectiveFrom: monday,
      },
      201,
    );
    assert.deepEqual(
      (await grid(monday)).rows.map((row) => row.scheduledShiftIds.sort()),
      [[morning, evening].sort(), [evening]],
    );
    assert.deepEqual(
      (await grid(tuesday)).rows.map((row) => row.scheduledShiftIds),
      [[morning], []],
    );
    assert.equal(
      (await grid(tuesday, primary, { status: "not_scheduled" })).rows[0]
        .employee.id,
      other.id,
    );
    assert.deepEqual(
      (await grid(nextMonday)).rows[0].scheduledShiftIds.sort(),
      [morning, evening].sort(),
    );
    assert.deepEqual((await grid("2026-12-07")).rows[0].scheduledShiftIds, []);
    const mark = (shiftId, attendance = "present") => ({
      shiftId,
      status: attendance,
    });
    await send(
      "/attendance/bulk",
      "POST",
      {
        workDate: monday,
        records: [
          { employeeId: first.id, shiftMarks: [mark(morning)] },
          { employeeId: other.id, shiftMarks: [mark(morning)] },
        ],
      },
      409,
    );
    assert.ok((await grid(monday)).rows.every((row) => !row.revision));
    await send("/attendance/bulk", "POST", {
      workDate: monday,
      records: [
        { employeeId: first.id, shiftMarks: [mark(morning)] },
        { employeeId: other.id, shiftMarks: [mark(evening, "day_off")] },
      ],
    });
    assert.deepEqual(
      (await grid(monday)).rows.map((row) =>
        row.shifts.map((shift) => [shift.shiftId, shift.status]),
      ),
      [[[morning, "present"]], [[evening, "day_off"]]],
    );
    const pageOne = await send(
      `${root}/people?branchId=${primary}&page_size=1`,
    );
    const pageTwo = await send(
      `${root}/people?branchId=${primary}&page_size=1&page=2`,
    );
    assert.deepEqual(
      pageOne.employees.map((employee) => employee.id),
      [first.id],
    );
    assert.equal(pageOne.hasMore, true);
    assert.deepEqual(
      pageTwo.employees.map((employee) => employee.id),
      [other.id],
    );
    assert.equal(pageTwo.hasMore, false);
    const bulkSchedule = {
      employeeIds: [first.id, other.id],
      shiftIds: [morning, evening],
      weekdays: ["wed"],
      effectiveFrom: "2032-04-01",
      effectiveTo: "2032-04-30",
    };
    assert.deepEqual(await send(specific("/bulk"), "POST", bulkSchedule, 201), {
      saved: 4,
      skipped: 0,
    });
    for (const employee of [first, other]) {
      const result = await send(`/${employee.id}/shift-assignments`);
      const saved = result.assignments.filter(
        (item) => item.effectiveFrom === bulkSchedule.effectiveFrom,
      );
      assert.deepEqual(
        saved.map((item) => item.shiftId).sort(),
        [morning, evening].sort(),
      );
      assert.ok(
        saved.every(
          (item) =>
            item.branch.id === primary &&
            item.effectiveTo === bulkSchedule.effectiveTo &&
            item.weekdays.join() === "wed",
        ),
      );
      const paginated = await send(
        `/${employee.id}/shift-assignments?page_size=1&page=2`,
      );
      assert.equal(paginated.total, result.total);
      assert.equal(paginated.page, 2);
      assert.equal(paginated.assignments[0].id, result.assignments[1].id);
    }
    const profilePath = `/${other.id}/shift-assignments`;
    const beforeConflict = (await send(profilePath)).total;
    const beforeFirst = (await send(`/${first.id}/shift-assignments`)).total;
    const overlappingBulk = {
      employeeIds: [first.id, other.id],
      shiftIds: [morning],
      weekdays: ["mon", "tue"],
      effectiveFrom: monday,
      effectiveTo: nextMonday,
    };
    assert.deepEqual(
      await send(specific("/bulk"), "POST", overlappingBulk, 201),
      { saved: 1, skipped: 1 },
    );
    assert.equal((await send(profilePath)).total, beforeConflict + 1);
    assert.equal(
      (await send(`/${first.id}/shift-assignments`)).total,
      beforeFirst,
    );
    assert.deepEqual(await send(specific("/bulk"), "POST", overlappingBulk), {
      saved: 0,
      skipped: 2,
    });
    const allSchedule = {
      allEmployees: true,
      shiftIds: [morning, evening],
      weekdays: ["mon", "tue", "wed", "thu", "fri", "sat", "sun"],
      effectiveFrom: "2030-01-07",
      effectiveTo: "2030-01-07",
    };
    await send(
      specific(),
      "POST",
      {
        ...overlappingBulk,
        employeeId: first.id,
        shiftIds: [morning],
        weekdays: ["mon"],
        effectiveFrom: allSchedule.effectiveFrom,
        effectiveTo: allSchedule.effectiveTo,
      },
      201,
    );
    assert.deepEqual(await send(specific("/bulk"), "POST", allSchedule, 201), {
      saved: 2,
      skipped: 2,
    });
    assert.equal(
      (await send(`/${first.id}/shift-assignments`)).assignments.find(
        (item) =>
          item.effectiveFrom === allSchedule.effectiveFrom &&
          item.shiftId === evening,
      ).weekdays.length,
      7,
    );
    assert.deepEqual(
      await send(
        specific("/bulk"),
        "POST",
        {
          ...allSchedule,
          effectiveFrom: "2030-02-02",
          effectiveTo: "2030-02-02",
          excludedEmployeeIds: [other.id],
        },
        201,
      ),
      { saved: 2, skipped: 0 },
    );
    assert.ok(
      !(await send(profilePath)).assignments.some(
        (item) => item.effectiveFrom === "2030-02-02",
      ),
    );
    await send(
      specific("/bulk"),
      "POST",
      { ...allSchedule, employeeIds: [first.id] },
      400,
    );
    await send(
      specific("/bulk"),
      "POST",
      { ...bulkSchedule, employeeIds: [other.id, other.id] },
      400,
    );
    await send(profilePath, "GET", undefined, 404, outsider);
    await prepare(
      "UPDATE employee SET photo_id=? WHERE business_id=? AND id=?",
      "test-photo",
      business,
      first.id,
    ).run();
    assert.equal(
      (await grid(monday)).rows.find((row) => row.employee.id === first.id)
        .employee.hasPhoto,
      true,
    );

    const editable = (await send(specific())).assignments.find(
      (item) =>
        item.employee.id === first.id &&
        item.shiftId === morning &&
        item.effectiveFrom === monday &&
        item.weekdays.includes("mon"),
    );
    const update = {
      revision: editable.revision,
      effectiveFrom: nextMonday,
      effectiveTo: nextMonday,
      weekdays: ["mon"],
    };
    await send(specific(`/${editable.id}`), "PATCH", update);
    await send(specific(`/${editable.id}`), "PATCH", update, 409);
    const historical = (await grid(monday)).rows[0];
    assert.deepEqual(historical.scheduledShiftIds, [evening]);
    assert.equal(historical.shifts[0].status, "present");
    await send(specific(`/${editable.id}`), "PATCH", update, 404, outsider);

    await prepare(
      "INSERT INTO branches(id,business_id,slug,name) VALUES (?,?,'second','Second')",
      second,
      business,
    ).run();
    const secondShift = await shift(second, "Second Morning");
    await send(
      specific("", second),
      "POST",
      { ...firstSchedule, shiftIds: [secondShift] },
      404,
    );
    const manager = `${business}-manager`;
    await account(manager, business, "manager");
    await prepare(
      "UPDATE memberships SET branch_access_restricted=1 WHERE business_id=? AND user_id=?",
      business,
      manager,
    ).run();
    await prepare(
      "INSERT INTO user_branch_grants(business_id,user_id,branch_id) VALUES (?,?,?)",
      business,
      manager,
      primary,
    ).run();
    const managerToken = await adminLogin(manager);
    const managerOptions = await send(
      `${root}/options`,
      "GET",
      undefined,
      200,
      managerToken,
    );
    assert.deepEqual(
      managerOptions.branches.map((branch) => branch.id),
      [primary],
    );
    await send(specific("", second), "GET", undefined, 404, managerToken);
    const multiBranch = await send(`/${other.id}`);
    await send(`/${other.id}`, "PATCH", {
      revision: multiBranch.revision,
      branchIds: [primary, second],
      primaryBranchId: primary,
    });
    await send(
      specific("", second),
      "POST",
      { ...firstSchedule, employeeId: other.id, shiftIds: [secondShift] },
      201,
    );
    assert.deepEqual(
      new Set(
        (await send(profilePath)).assignments.map((item) => item.branch.id),
      ),
      new Set([primary, second]),
    );
    const visible = await send(
      profilePath,
      "GET",
      undefined,
      200,
      managerToken,
    );
    assert.ok(visible.total > 0);
    assert.ok(visible.assignments.every((item) => item.branch.id === primary));
    const today = (await send(`${root}/options`)).today;
    const todaysShift = await shift(second, "Today Test Shift");
    await send(
      specific("", second),
      "POST",
      {
        employeeId: other.id,
        shiftIds: [todaysShift],
        weekdays: ["mon", "tue", "wed", "thu", "fri", "sat", "sun"],
        effectiveFrom: today,
        effectiveTo: today,
      },
      201,
    );
    await send("/attendance/bulk", "POST", {
      branchId: second,
      workDate: today,
      records: [{ employeeId: other.id, shiftMarks: [mark(todaysShift)] }],
    });
    const dailyStatusPath = `/${other.id}/today-attendance`;
    const preferred = await send(`${dailyStatusPath}?branchId=${second}`);
    assert.deepEqual(preferred, {
      workDate: today,
      branch: { id: second, name: "Second" },
      status: "present",
    });
    assert.equal((await send(dailyStatusPath)).branch.id, primary);
    const restrictedStatus = await send(
      `${dailyStatusPath}?branchId=${second}`,
      "GET",
      undefined,
      200,
      managerToken,
    );
    assert.equal(restrictedStatus.branch.id, primary);
    assert.notEqual(restrictedStatus.status, "present");
    await send(dailyStatusPath, "GET", undefined, 404, outsider);
    await send(
      specific("/bulk", second),
      "POST",
      { ...allSchedule, shiftIds: [secondShift] },
      404,
      managerToken,
    );
    await send(
      specific("/bulk", second),
      "POST",
      { ...allSchedule, shiftIds: [secondShift] },
      404,
      managerToken,
    );
    const transferred = await send(`/${first.id}`);
    await send(`/${first.id}`, "PATCH", {
      revision: transferred.revision,
      branchIds: [second],
      primaryBranchId: second,
    });
    const beforeWrongBranch = (await send(profilePath)).total;
    await send(
      specific("/bulk"),
      "POST",
      {
        ...bulkSchedule,
        effectiveFrom: "2033-04-01",
        effectiveTo: "2033-04-30",
      },
      404,
    );
    assert.equal((await send(profilePath)).total, beforeWrongBranch);
    const branchWideDate = "2033-04-02";
    assert.deepEqual(
      await send(
        specific("/bulk"),
        "POST",
        {
          ...allSchedule,
          effectiveFrom: branchWideDate,
          effectiveTo: branchWideDate,
        },
        201,
        managerToken,
      ),
      { saved: 2, skipped: 0 },
    );
    const branchWideEmployees = await prepare(
      `SELECT DISTINCT employee_id FROM employee_shift_assignment
       WHERE business_id=? AND effective_from=?`,
      business,
      branchWideDate,
    ).all();
    assert.deepEqual(branchWideEmployees.results, [{ employee_id: other.id }]);
    const historicalRead = await send(
      `/attendance?${new URLSearchParams({ workDate: monday, branchId: primary, punches: "0" })}`,
      "GET",
      undefined,
      200,
      managerToken,
    );
    assert.equal(
      historicalRead.rows.find((row) => row.employee.id === first.id).employee
        .hasPhoto,
      false,
    );
    const byBranch = await send(specific());
    assert.ok(
      byBranch.assignments
        .filter((item) => item.employee.id === first.id)
        .every((item) => item.retiredOn && !item.canEdit),
    );
    assert.deepEqual(
      (await grid(monday, second)).rows[0].scheduledShiftIds,
      [],
    );
    await send(
      specific("", second),
      "POST",
      { ...firstSchedule, shiftIds: [secondShift] },
      201,
    );
    assert.deepEqual(
      (await grid(nextMonday, second)).rows[0].scheduledShiftIds,
      [secondShift],
    );
    assert.equal(
      (await grid(monday)).rows.find((row) => row.employee.id === first.id)
        .status,
      "present",
    );
    const future = "2035-01-01";
    await send(
      specific(),
      "POST",
      {
        employeeId: other.id,
        shiftIds: [morning],
        weekdays: ["mon", "tue", "wed", "thu", "fri", "sat", "sun"],
        effectiveFrom: future,
      },
      201,
    );
    const futureAssignment = (await send(specific())).assignments.find(
      (item) => item.effectiveFrom === future,
    );
    assert.ok(
      (await grid(future)).rows
        .find((row) => row.employee.id === other.id)
        .scheduledShiftIds.includes(morning),
    );
    const end = { action: "end", revision: futureAssignment.revision };
    await send(specific(`/${futureAssignment.id}`), "PATCH", end);
    await send(specific(`/${futureAssignment.id}`), "PATCH", end, 409);
    assert.ok(
      !(await grid(future)).rows
        .find((row) => row.employee.id === other.id)
        .scheduledShiftIds.includes(morning),
    );
  });
}
