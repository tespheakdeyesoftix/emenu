export function employeeAttendanceCases({
  test,
  assert,
  prepare,
  request,
  status,
  account,
  adminLogin,
}) {
  test("Employee attendance and leave enforce daily calculations, atomic saves, and branch permissions", async () => {
    const business = "attendance-test";
    const foreign = "attendance-other";
    const secondBranch = "attendance-second";
    const date = "2026-12-04";
    const nextDate = "2026-12-05";
    const ownerName = `${business}-owner`;
    const managerName = `${business}-manager`;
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
    await account(managerName, business, "manager");
    const primary = await prepare(
      "SELECT id FROM branches WHERE business_id=? AND is_default=1",
      business,
    ).first("id");
    const owner = await adminLogin(ownerName);
    const manager = await adminLogin(managerName);
    const outsider = await adminLogin(`${foreign}-owner`);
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
    const access = async (token) =>
      (await status(await request("/api/admin/workspace-access", token), 200))
        .accessibleControlPages;
    assert.ok((await access(owner)).includes("employeeShiftSettings"));
    assert.ok((await access(owner)).includes("employeeLeaveTypes"));
    assert.ok((await access(manager)).includes("employeeAttendance"));
    assert.ok((await access(manager)).includes("employeeLeaveRequests"));
    assert.ok(!(await access(manager)).includes("employeeShiftSettings"));
    await send("/settings/shifts", "GET", undefined, 403, manager);
    await send("/settings/leaveTypes", "GET", undefined, 403, manager);

    const initial = await send("/settings/shifts");
    assert.deepEqual(initial.items, []);
    const shiftInput = {
      name: "Afternoon",
      startTime: "14:00",
      endTime: "22:00",
      endsNextDay: false,
      isActive: true,
    };
    const added = await send(
      "/settings/shifts",
      "POST",
      { ...shiftInput, revision: initial.revision },
      201,
    );
    const afternoon = added.items[0].id;
    await send(
      "/settings/shifts",
      "POST",
      { ...shiftInput, name: "Other", revision: initial.revision },
      409,
    );
    const settings = await send(
      "/settings/shifts",
      "POST",
      {
        ...shiftInput,
        name: "Night",
        startTime: "22:00",
        endTime: "06:00",
        endsNextDay: true,
        revision: added.revision,
      },
      201,
    );
    const night = settings.items[1].id;
    const first = await send(
      "",
      "POST",
      { employeeCode: "ATT-A", employeeName: "Dara" },
      201,
    );
    const second = await send(
      "",
      "POST",
      { employeeCode: "ATT-B", employeeName: "Sophea" },
      201,
    );
    const readDay = (
      workDate = date,
      branchId = "",
      token = owner,
      expected = 200,
      params = {},
    ) =>
      send(
        `/attendance?${new URLSearchParams({ workDate, branchId, ...params })}`,
        "GET",
        undefined,
        expected,
        token,
      );
    assert.equal((await readDay()).rows[0].status, "not_scheduled");
    const { today } = await send("/attendance/options");
    const earlierDate = today < date ? today : date;
    const pastDate = new Date(
      Date.parse(`${earlierDate}T00:00:00Z`) - 86_400_000,
    )
      .toISOString()
      .slice(0, 10);
    const beforeBackfill = await readDay(pastDate);
    assert.ok(
      beforeBackfill.rows.every(
        (row) =>
          row.canEdit && row.canBackfill && row.status === "not_scheduled",
      ),
    );
    assert.ok((await readDay(today)).rows.every((row) => !row.canBackfill));

    const backfill = {
      workDate: pastDate,
      backfill: true,
      records: [
        {
          employeeId: first.id,
          shiftMarks: [{ shiftId: afternoon, status: "present" }],
        },
        {
          employeeId: second.id,
          shiftMarks: [{ shiftId: afternoon, status: "absent" }],
        },
      ],
    };
    await send(
      "/attendance/bulk",
      "POST",
      { ...backfill, backfill: false },
      409,
    );
    await send(
      "/attendance/bulk",
      "POST",
      { ...backfill, workDate: today },
      409,
    );
    const foreignBranch = await prepare(
      "SELECT id FROM branches WHERE business_id=? AND is_default=1",
      foreign,
    ).first("id");
    await send(
      "/attendance/bulk",
      "POST",
      { ...backfill, branchId: foreignBranch },
      404,
    );
    await send("/attendance/bulk", "POST", backfill, 200, manager);
    const backfilledDay = await readDay(pastDate);
    assert.deepEqual(
      backfilledDay.rows.map((row) => row.status),
      ["present", "absent"],
    );
    assert.ok(
      backfilledDay.rows.every((row) => row.scheduledShiftIds.length === 0),
    );
    const absencePath = `/attendance?workDate=${pastDate}&status=absent&status=day_off&punches=0`;
    const absences = await send(absencePath);
    assert.equal(absences.counts.present, 1);
    assert.deepEqual(
      absences.rows.map((row) => row.status),
      ["absent"],
    );
    await send("/attendance", "PUT", {
      employeeId: second.id,
      workDate: pastDate,
      revision: backfilledDay.rows[1].revision,
      dayOff: false,
      marksOnly: true,
      backfill: true,
      shifts: [{ shiftId: afternoon, status: "day_off" }],
    });
    assert.equal((await readDay(pastDate)).rows[1].shifts[0].status, "day_off");
    await send("/attendance/bulk", "POST", {
      workDate: pastDate,
      records: [
        {
          employeeId: first.id,
          revision: backfilledDay.rows[0].revision,
          shiftMarks: [{ shiftId: afternoon, status: "absent" }],
        },
      ],
    });
    const absentOrOff = await send(absencePath);
    assert.equal(absentOrOff.total, 2);
    assert.deepEqual(
      absentOrOff.rows.map((row) => row.status),
      ["absent", "day_off"],
    );
    const assignShifts = (employeeId, branchId = primary) =>
      send(
        `/attendance/shift-assignments?branchId=${branchId}`,
        "POST",
        {
          employeeId,
          shiftIds: [afternoon, night],
          weekdays: ["mon", "tue", "wed", "thu", "fri", "sat", "sun"],
          effectiveFrom: date,
        },
        201,
      );
    await assignShifts(first.id);
    await assignShifts(second.id);
    assert.equal((await readDay()).rows[0].status, "unmarked");
    const unmarked = await readDay(date, primary, owner, 200, {
      status: "unmarked",
      page_size: "1",
      page: "2",
    });
    assert.equal(unmarked.total, 2);
    assert.deepEqual(
      unmarked.rows.map((row) => row.employee.id),
      [second.id],
    );
    await readDay(date, primary, owner, 400, { status: "pending" });
    const punch = (type, day, time, id) => ({
      type,
      localTime: `${day}T${time}`,
      id,
    });
    const input = {
      employeeId: first.id,
      workDate: date,
      revision: null,
      dayOff: false,
      shifts: [
        {
          shiftId: afternoon,
          status: "present",
          punches: [
            punch("check_in", date, "14:00"),
            punch("check_out", date, "16:00"),
            punch("check_in", date, "16:30"),
            punch("check_out", date, "21:00"),
          ],
        },
        {
          shiftId: night,
          status: "present",
          punches: [
            punch("check_in", date, "22:15"),
            punch("check_out", nextDate, "05:45"),
          ],
        },
      ],
    };
    await send("/attendance", "PUT", input);
    let row = (await readDay()).rows.find(
      (item) => item.employee.id === first.id,
    );
    assert.equal((await readDay()).branchId, primary);
    assert.equal(row.status, "present");
    assert.equal(row.checkInTime, "2026-12-04T07:00:00.000Z");
    assert.equal(row.checkOutTime, "2026-12-04T22:45:00.000Z");
    assert.equal(
      row.isLateCheckIn,
      false,
      "only the first shift drives the late flag",
    );
    assert.equal(row.isEarlyCheckOut, true);
    assert.equal(row.shifts[0].workedMinutes, 390);
    await send("/attendance", "PUT", input, 409);
    await send(
      "/attendance/bulk",
      "POST",
      {
        workDate: date,
        records: [
          { employeeId: second.id },
          { employeeId: first.id, revision: row.revision },
        ],
        mark: "absent",
        shiftIds: [afternoon],
      },
      409,
    );
    assert.equal(
      (await readDay()).rows.find((item) => item.employee.id === second.id)
        .status,
      "unmarked",
    );
    await send("/attendance/bulk", "POST", {
      workDate: date,
      records: [{ employeeId: second.id }],
      mark: "day_off",
    });
    assert.equal(
      (await readDay()).rows.find((item) => item.employee.id === second.id)
        .status,
      "day_off",
    );
    const dayOff = await readDay(date, primary, owner, 200, {
      status: "day_off",
      page_size: "1",
    });
    assert.equal(dayOff.total, 1);
    assert.deepEqual(
      dayOff.rows.map((row) => row.employee.id),
      [second.id],
    );
    const present = await readDay(date, primary, owner, 200, {
      status: "present",
      q: "ATT-A",
    });
    assert.equal(present.total, 1);
    assert.deepEqual(
      present.rows.map((row) => row.employee.id),
      [first.id],
    );
    assert.equal(
      (
        await readDay(date, primary, owner, 200, {
          status: "present",
          q: "ATT-B",
        })
      ).total,
      0,
    );

    const edited = input.shifts.map((shift, index) => ({
      ...shift,
      punches: shift.punches.map((value, punchIndex) => ({
        ...value,
        id: row.shifts[index].punches[punchIndex].id,
      })),
    }));
    edited[1].punches.pop();
    edited[0].punches[0].localTime = `${date}T14:10`;
    await send("/attendance", "PUT", {
      ...input,
      revision: row.revision,
      shifts: edited,
      correctionNote: "Verified arrival and prior checkout entry",
    });
    row = (await readDay()).rows.find((item) => item.employee.id === first.id);
    assert.equal(row.isLateCheckIn, true);
    assert.equal(row.isEarlyCheckOut, null);
    assert.equal(row.shifts[1].missingCheckout, true);
    assert.equal(row.history.filter((item) => item.correctionOfId).length, 2);
    assert.equal(row.checkOutTime, "2026-12-04T14:00:00.000Z");
    await send(`/settings/shifts/${afternoon}`, "PATCH", {
      ...shiftInput,
      name: "Renamed",
      startTime: "14:30",
      revision: settings.revision,
    });
    assert.equal((await readDay()).rows[0].shifts[0].name, "Afternoon");

    await prepare(
      "INSERT INTO branches(id,business_id,slug,name) VALUES (?,?,'second','Second')",
      secondBranch,
      business,
    ).run();
    const secondSettings = await send(
      `/settings/shifts?branchId=${secondBranch}`,
    );
    const secondSettingsSaved = await send(
      `/settings/shifts?branchId=${secondBranch}`,
      "POST",
      {
        ...shiftInput,
        name: "Second Branch Morning",
        revision: secondSettings.revision,
      },
      201,
    );
    assert.equal(secondSettingsSaved.items[0].name, "Second Branch Morning");
    assert.ok(
      !(await send(`/settings/shifts?branchId=${primary}`)).items.some(
        (shift) => shift.id === secondSettingsSaved.items[0].id,
      ),
    );
    const shared = await send(
      "",
      "POST",
      {
        employeeCode: "ATT-C",
        employeeName: "Shared",
        branchIds: [primary, secondBranch],
        primaryBranchId: primary,
      },
      201,
    );
    await assignShifts(shared.id);
    await prepare(
      "UPDATE memberships SET branch_access_restricted=1 WHERE business_id=? AND user_id=?",
      business,
      managerName,
    ).run();
    await prepare(
      "INSERT INTO user_branch_grants(business_id,user_id,branch_id) VALUES (?,?,?)",
      business,
      managerName,
      primary,
    ).run();
    await readDay(date, secondBranch, manager, 404);
    await readDay(date, primary, outsider, 404);
    const summary = (branchId = "", token = owner, expected = 200) =>
      send(`/attendance/summary?branchId=${branchId}`, "GET", undefined, expected, token);
    const allBranches = await summary();
    const primarySummary = await summary(primary);
    const secondSummary = await summary(secondBranch);
    assert.equal(allBranches.branchCount, 2);
    assert.equal(primarySummary.workDate, today);
    assert.deepEqual(primarySummary.counts, (await readDay(today, primary)).counts);
    assert.deepEqual(allBranches.counts, Object.fromEntries(
      Object.entries(primarySummary.counts).map(([key, count]) => [key, count + secondSummary.counts[key]]),
    ));
    assert.deepEqual(await summary("", manager), primarySummary);
    await summary(secondBranch, manager, 404);
    await summary(primary, outsider, 404);
    await send("/attendance", "PUT", input, 404, outsider);
    assert.ok(
      (await readDay(date, "", manager)).rows.some(
        (item) => item.employee.id === shared.id,
      ),
    );
    const typeSettings = await send("/settings/leaveTypes");
    const types = await send(
      "/settings/leaveTypes",
      "POST",
      { name: "Personal", revision: typeSettings.revision },
      201,
    );
    const leaveTypeId = types.items[0].id;
    assert.equal((await send("/leave/options")).leaveTypes[0].id, leaveTypeId);

    const requestBody = {
      employeeId: shared.id,
      scope: "full_day",
      fromDate: nextDate,
      toDate: nextDate,
      leaveTypeId,
      reason: "Private reason",
    };
    await send("/leave", "POST", requestBody, 403, manager);
    const submitted = await send("/leave", "POST", requestBody, 201);
    assert.ok(
      !(await send("/leave", "GET", undefined, 200, manager)).requests.some(
        (item) => item.id === submitted.id,
      ),
    );
    const pending = (await send("/leave")).requests.find(
      (item) => item.id === submitted.id,
    );
    assert.equal(pending.branches.length, 2);
    const pendingAt = (branchId, token = owner, expected = 200) =>
      send(`/leave?status=pending&countOnly=1&branchId=${branchId}`, "GET", undefined, expected, token);
    assert.deepEqual(await pendingAt(primary), { total: 1 });
    assert.equal((await pendingAt(secondBranch)).total, 1);
    assert.equal((await pendingAt(primary, manager)).total, 0);
    await pendingAt(secondBranch, manager, 404);
    await send(
      `/leave/${submitted.id}`,
      "PATCH",
      { revision: pending.revision, status: "approved" },
      404,
      manager,
    );
    await send(`/leave/${submitted.id}`, "PATCH", {
      revision: pending.revision,
      status: "approved",
    });
    const sharedDay = (await readDay(nextDate, "", manager)).rows.find(
      (item) => item.employee.id === shared.id,
    );
    assert.equal(sharedDay.status, "on_leave");
    assert.equal(JSON.stringify(sharedDay).includes("Private reason"), false);
    await send(
      "/attendance/bulk",
      "POST",
      {
        workDate: nextDate,
        records: [{ employeeId: shared.id }],
        mark: "present",
        shiftIds: [afternoon],
      },
      409,
      manager,
    );
    const approved = (await send("/leave")).requests.find(
      (item) => item.id === submitted.id,
    );
    await send(
      `/leave/${submitted.id}`,
      "PATCH",
      { revision: pending.revision, status: "cancelled" },
      409,
    );
    await send(`/leave/${submitted.id}`, "PATCH", {
      revision: approved.revision,
      status: "cancelled",
    });
    assert.equal(
      (await readDay(nextDate, "", manager)).rows.find(
        (item) => item.employee.id === shared.id,
      ).status,
      "unmarked",
    );

    const shiftRequest = await send(
      "/leave",
      "POST",
      { employeeId: first.id, scope: "shift", fromDate: date, shiftId: night },
      201,
      manager,
    );
    const shiftLeave = (
      await send("/leave", "GET", undefined, 200, manager)
    ).requests.find((item) => item.id === shiftRequest.id);
    await send(
      `/leave/${shiftLeave.id}`,
      "PATCH",
      { revision: shiftLeave.revision, status: "approved" },
      409,
      manager,
    );
    const partial = await send(
      "/leave",
      "POST",
      {
        employeeId: shared.id,
        scope: "shift",
        fromDate: nextDate,
        shiftId: night,
      },
      201,
      manager,
    );
    await send(
      "/attendance/bulk",
      "POST",
      {
        workDate: nextDate,
        records: [{ employeeId: shared.id }],
        mark: "absent",
        shiftIds: [night],
      },
      200,
      manager,
    );
    const partialLeave = (
      await send("/leave", "GET", undefined, 200, manager)
    ).requests.find((item) => item.id === partial.id);
    await send(
      `/leave/${partial.id}`,
      "PATCH",
      { revision: partialLeave.revision, status: "approved" },
      200,
      manager,
    );
    assert.equal(
      (await readDay(nextDate, "", manager)).rows.find(
        (item) => item.employee.id === shared.id,
      ).status,
      "on_leave",
    );
    const mixed = (await readDay(nextDate, "", manager)).rows.find(
      (item) => item.employee.id === shared.id,
    );
    assert.deepEqual(mixed.onLeaveShifts, [{ id: night, name: "Night" }]);
    assert.deepEqual(
      (
        await readDay(nextDate, primary, manager, 200, { status: "on_leave" })
      ).rows.map((row) => row.employee.id),
      [shared.id],
    );
    assert.equal(
      (await readDay(nextDate, primary, manager, 200, { status: "absent" }))
        .total,
      0,
    );
    await send(
      "/attendance/bulk",
      "POST",
      {
        workDate: nextDate,
        records: [{ employeeId: shared.id, revision: mixed.revision }],
        mark: "present",
        shiftIds: [afternoon],
      },
      200,
      manager,
    );
    assert.equal(
      (await readDay(nextDate, "", manager)).rows.find(
        (item) => item.employee.id === shared.id,
      ).status,
      "present",
    );
    assert.equal(
      (await readDay(nextDate, primary, manager, 200, { status: "on_leave" }))
        .total,
      0,
    );

    const overlapDate = "2026-12-06";
    const duplicateBody = {
      ...requestBody,
      fromDate: overlapDate,
      toDate: overlapDate,
    };
    const duplicateA = await send("/leave", "POST", duplicateBody, 201);
    const duplicateB = await send("/leave", "POST", duplicateBody, 201);
    const duplicateLeaves = (await send("/leave")).requests.filter((item) =>
      [duplicateA.id, duplicateB.id].includes(item.id),
    );
    const concurrent = await Promise.all(
      duplicateLeaves.map((item) =>
        request(`/api/admin/employees/leave/${item.id}`, owner, "PATCH", {
          revision: item.revision,
          status: "approved",
        }),
      ),
    );
    assert.deepEqual(
      concurrent.map((response) => response.status).sort(),
      [200, 409],
    );

    const bulkDate = "2026-12-07";
    await send(
      "/attendance/bulk",
      "POST",
      {
        workDate: bulkDate,
        records: [{ employeeId: first.id }, { employeeId: second.id }],
        mark: "absent",
        shiftIds: [afternoon, night],
      },
      200,
      manager,
    );
    const bulkRows = (await readDay(bulkDate, "", manager)).rows.filter(
      (item) => [first.id, second.id].includes(item.employee.id),
    );
    assert.deepEqual(
      bulkRows.map((item) => [item.status, item.shifts.length]),
      [
        ["absent", 2],
        ["absent", 2],
      ],
    );
    const bulkGrid = await readDay(bulkDate, primary, manager, 200, {
      status: "absent",
      page_size: "1",
      punches: "0",
    });
    assert.deepEqual(
      bulkGrid.shiftColumns.map((shift) => shift.name),
      ["Renamed", "Night"],
    );
    assert.deepEqual(bulkGrid.counts, {
      present: 0,
      absent: 2,
      day_off: 0,
      on_leave: 0,
      unmarked: 1,
      not_scheduled: 0,
      total: 3,
    });
    const bulkRecords = bulkRows.map((item) => ({
      employeeId: item.employee.id,
      revision: item.revision,
    }));
    await send(
      "/attendance/bulk",
      "POST",
      {
        workDate: bulkDate,
        records: bulkRecords,
        shiftMarks: [
          { shiftId: afternoon, status: "present" },
          { shiftId: night, status: "day_off" },
        ],
      },
      200,
      manager,
    );
    let mixedGrid = await readDay(bulkDate, primary, manager, 200, {
      status: "present",
      punches: "0",
    });
    assert.equal(mixedGrid.total, 2);
    assert.deepEqual(
      mixedGrid.rows.map((item) => item.shifts.map((shift) => shift.status)),
      [
        ["present", "day_off"],
        ["present", "day_off"],
      ],
    );
    await send(
      "/attendance/bulk",
      "POST",
      {
        workDate: bulkDate,
        records: [
          { employeeId: first.id, revision: mixedGrid.rows[0].revision },
        ],
        shiftMarks: [{ shiftId: afternoon, status: "day_off" }],
      },
      200,
      manager,
    );
    mixedGrid = await readDay(bulkDate, primary, manager, 200, {
      status: "day_off",
      punches: "0",
    });
    assert.deepEqual(
      mixedGrid.rows.map((item) => item.employee.id),
      [first.id],
    );
    assert.equal(mixedGrid.counts.present, 1);
    assert.equal(mixedGrid.counts.total, 3);
    const legacyGrid = await readDay(date, primary, manager, 200, {
      punches: "0",
    });
    const punchFree = legacyGrid.rows.find(
      (item) => item.employee.id === first.id,
    );
    assert.equal(punchFree.checkInTime, null);
    assert.deepEqual(punchFree.history, []);
    assert.ok(punchFree.shifts.every((shift) => !shift.punches.length));
    const oldPunches = (await readDay(date, primary, manager)).rows.find(
      (item) => item.employee.id === first.id,
    ).history;
    await send(
      "/attendance/bulk",
      "POST",
      {
        workDate: date,
        records: [{ employeeId: first.id, revision: punchFree.revision }],
        shiftMarks: [{ shiftId: night, status: "day_off" }],
      },
      200,
      manager,
    );
    assert.deepEqual(
      (await readDay(date, primary, manager)).rows.find(
        (item) => item.employee.id === first.id,
      ).history,
      oldPunches,
    );
    const oldDayOff = legacyGrid.rows.find(
      (item) => item.employee.id === second.id,
    );
    await send(
      "/attendance/bulk",
      "POST",
      {
        workDate: date,
        records: [{ employeeId: second.id, revision: oldDayOff.revision }],
        shiftMarks: [{ shiftId: afternoon, status: "absent" }],
      },
      200,
      manager,
    );
    const revisedDayOff = (await readDay(date, primary, manager)).rows.find(
      (item) => item.employee.id === second.id,
    );
    assert.equal(revisedDayOff.dayOff, false);
    assert.deepEqual(
      revisedDayOff.shifts.map((shift) => shift.status),
      ["absent", "day_off"],
    );

    const profile = await send(`/${first.id}`);
    await send(
      `/${first.id}?revision=${profile.revision}`,
      "DELETE",
      undefined,
      409,
    );
    await send(
      `/${first.id}`,
      "PATCH",
      {
        revision: profile.revision,
        branchIds: [secondBranch],
        primaryBranchId: secondBranch,
      },
      200,
    );
    assert.ok(
      (await readDay(date, "", manager)).rows.some(
        (item) => item.employee.id === first.id,
      ),
    );
    const transferredDay = (
      await readDay(pastDate, primary, manager)
    ).rows.find((row) => row.employee.id === first.id);
    assert.equal(transferredDay.canBackfill, false);
    await send(
      "/attendance/bulk",
      "POST",
      {
        workDate: pastDate,
        backfill: true,
        records: [
          {
            employeeId: first.id,
            revision: transferredDay.revision,
            shiftMarks: [{ shiftId: night, status: "present" }],
          },
        ],
      },
      409,
      manager,
    );
    await prepare(
      "DELETE FROM user_branch_grants WHERE business_id=? AND user_id=?",
      business,
      managerName,
    ).run();
    await readDay(date, primary, manager, 404);
    await send(
      `/leave/${partial.id}`,
      "PATCH",
      { revision: partialLeave.revision, status: "cancelled" },
      404,
      manager,
    );
    await prepare(
      "UPDATE business_subscriptions SET current_period_end_at='2000-01-01T00:00:00Z' WHERE business_id=?",
      business,
    ).run();
    assert.equal((await readDay(date, primary)).rows[0].canEdit, false);
    assert.ok(
      (await readDay(pastDate, primary)).rows.every((row) => !row.canBackfill),
    );
    await send("/attendance", "PUT", { ...input, branchId: primary }, 402);
    await prepare(
      "UPDATE businesses SET disabled_control_modules_json='[\"employees\"]' WHERE id=?",
      business,
    ).run();
    await readDay(date, primary, owner, 403);
    await send("/leave", "GET", undefined, 403);
  });
}
