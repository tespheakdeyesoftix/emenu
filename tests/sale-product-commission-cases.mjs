export function saleProductCommissionCases({
  test,
  assert,
  prepare,
  fixture,
  request,
  status,
  start,
  read,
  write,
  account,
  adminLogin,
  randomUUID,
  runtime,
}) {
  const employeeApi = "/api/admin/employees";
  const adminApi = "/api/admin/pos";
  const registerApi = "/api/integrations/pos/v1";
  test("Sale product commissions persist through branch-scoped sales APIs and bill splits", async () => {
    const f = await fixture("sale-commission-spa");
    const other = await fixture("sale-commission-foreign");
    const profile = await f.profile("Spa counter");
    const token = await start(profile, f.discovery);
    const wrongProfile = await start(
      await f.profile("Other counter"),
      f.discovery,
    );
    const send = (
      token,
      path,
      method = "GET",
      body,
      expected = 200,
      key = randomUUID(),
    ) =>
      request(path, token, method, body, key).then((response) =>
        status(response, expected),
      );
    const employee = (fixture, name, branch = fixture.branch, gender) =>
      send(
        fixture.token,
        employeeApi,
        "POST",
        {
          employeeCode: name,
          employeeName: name,
          gender,
          branchIds: [branch],
          allowPosAssignment: true,
        },
        201,
      );
    const saleId = randomUUID();
    const salePath = `/sales/${saleId}`;
    const bill = await write(token, `${salePath}/submit`, {
      lines: [{ ...f.line, quantity: 2 }],
    });
    const item = bill.lines[0].id;
    const linePath = `${salePath}/products/${item}/commissions`;
    const controlPath = adminApi + linePath;
    await send(f.token, controlPath, "GET", undefined, 403);
    await send(token, registerApi + linePath, "GET", undefined, 403);
    await send(token, registerApi + "/therapists", "GET", undefined, 403);
    await prepare(
      "UPDATE businesses SET business_type='Spa & Massage',business_type_group='health_beauty' WHERE id=?",
      f.business,
    ).run();
    const main = await prepare(
      "SELECT id FROM branches WHERE business_id=? AND is_default=1",
      f.business,
    ).first("id");
    const therapist = await employee(f, "Therapist", f.branch, "Male");
    const directory = await read(token, "/employee-assignments");
    const assignable = directory.employees.find(row => row.id === therapist.id);
    assert.ok(assignable);
    assert.equal(Object.hasOwn(assignable, "gender"), false);
    const wrongBranch = await employee(f, "Main branch therapist", main);
    const outsider = await employee(other, "Foreign therapist");
    const initial = await send(f.token, controlPath);
    assert.equal(initial.sale_product_id, item);
    assert.equal(initial.branch_id, f.branch);
    assert.equal(initial.currency, "USD");
    assert.deepEqual(initial.commissions, []);
    assert.deepEqual(await send(token, registerApi + linePath), initial);
    await send(other.token, controlPath, "GET", undefined, 404);
    await send(wrongProfile, registerApi + linePath, "GET", undefined, 404);
    await send(
      f.token,
      `${adminApi}${salePath}/products/wrong-product/commissions`,
      "GET",
      undefined,
      404,
    );
    const managerName = "limited-commission-manager";
    await account(managerName, f.business, "manager");
    await prepare(
      "UPDATE memberships SET branch_access_restricted=1 WHERE business_id=? AND user_id=?",
      f.business,
      managerName,
    ).run();
    await prepare(
      "INSERT INTO user_branch_grants(business_id,user_id,branch_id) VALUES (?,?,?)",
      f.business,
      managerName,
      main,
    ).run();
    const manager = await adminLogin(managerName);
    await send(manager, controlPath, "GET", undefined, 404);
    await send(
      manager,
      controlPath,
      "PUT",
      { revision: initial.revision, commissions: [] },
      404,
    );
    const standard = {
      employee_id: therapist.id,
      rate_type: "standard_rate",
      rate: 425,
      duration_min: 60,
      note: "60-minute massage",
    };
    const overtime = {
      employee_id: therapist.id,
      rate_type: "ot_rate",
      rate: 100,
      duration_min: 30,
      note: null,
    };
    const put = (rows, expected = 200, revision = initial.revision, key) =>
      send(
        token,
        registerApi + linePath,
        "PUT",
        { revision, commissions: rows },
        expected,
        key,
      );
    for (const bad of [
      { ...standard, employee_id: wrongBranch.id },
      { ...standard, employee_id: outsider.id },
      { ...standard, rate_type: "overtime" },
      { ...standard, rate: -1 },
      { ...standard, rate: 4.25 },
      { ...standard, duration_min: 0 },
      { ...standard, duration_min: 1.5 },
    ])
      await put([bad], 400);
    await put([standard, standard], 400);
    const key = randomUUID();
    const saved = await put([standard, overtime], 200, initial.revision, key);
    assert.equal(saved.revision, initial.revision + 1);
    assert.deepEqual(saved.commissions, [overtime, standard]);
    assert.deepEqual(
      await put([standard, overtime], 200, initial.revision, key),
      saved,
    );
    const persisted = await send(f.token, controlPath);
    assert.deepEqual(persisted.commissions, [overtime, standard]);
    const assignedBoard = await read(token, "/therapists");
    assert.equal(assignedBoard.branch_id, f.branch);
    assert.equal(assignedBoard.absent_today, 0);
    assert.equal(assignedBoard.absent_or_day_off_today, 0);
    assert.deepEqual(assignedBoard.therapists.map(row => row.id), [therapist.id]);
    assert.equal(assignedBoard.therapists[0].gender, "male");
    assert.equal(assignedBoard.therapists[0].assignments.length, 1);
    assert.equal(assignedBoard.therapists[0].assignments[0].sale_id, saleId);
    assert.equal(assignedBoard.therapists[0].assignments[0].duration_min, 60);
    assert.equal(assignedBoard.therapists[0].completed_today, 0);
    assert.equal(assignedBoard.therapists[0].served_minutes_today, 0);
    const openCommissionDetail = await read(token, "/therapists/" + therapist.id + "/commissions");
    assert.deepEqual(openCommissionDetail.commissions, []);
    await read(token, "/therapists/" + wrongBranch.id + "/commissions", 404);
    await read(token, "/therapists/" + outsider.id + "/commissions", 404);
    assert.deepEqual(assignedBoard.therapists[0].earned_today, { USD: 0 });
    await put([], 409);
    assert.deepEqual(await send(f.token, controlPath), persisted);
    const profileRow = await send(f.token, `${employeeApi}/${therapist.id}`);
    const blocked = await send(
      f.token,
      `${employeeApi}/${therapist.id}?revision=${profileRow.revision}`,
      "DELETE",
      undefined,
      409,
    );
    assert.equal(blocked.code, "EMPLOYEE_HAS_COMMISSIONS");
    await assert.rejects(
      prepare(
        `INSERT INTO sale_product_commission(business_id,branch_id,sale_product_id,employee_id,rate_type,rate_minor)
       VALUES (?,?,?,?,'standard_rate',500)`,
        other.business,
        other.branch,
        item,
        outsider.id,
      ).run(),
      /TENANT_REFERENCE_INVALID/,
    );

    const secondId = randomUUID();
    await write(
      token,
      `${salePath}/split`,
      {
        expected_total_minor: bill.total_minor,
        revision: saved.revision,
        line_keys: [bill.lines[0].line_key],
        parts: [
          { id: saleId, quantities: [1000], total_minor: bill.total_minor / 2 },
          {
            id: secondId,
            quantities: [1000],
            total_minor: bill.total_minor / 2,
          },
        ],
      },
      200,
    );
    const second = await read(token, `/sales/${secondId}`);
    assert.notEqual(second.lines[0].id, item);
    const splitCommissions = await send(
      token,
      `${registerApi}/sales/${secondId}/products/${second.lines[0].id}/commissions`,
    );
    assert.deepEqual(splitCommissions.commissions, [overtime, standard]);
    await write(token, `${salePath}/split`, { restore: true }, 200);
    const restored = await send(f.token, controlPath);
    assert.deepEqual(restored.commissions, [overtime, standard]);
    const changed = await send(f.token, controlPath, "PUT", {
      revision: restored.revision,
      commissions: [{ ...standard, rate: 500 }],
    });
    assert.deepEqual(changed.commissions, [{ ...standard, rate: 500 }]);
    assert.deepEqual(await send(token, registerApi + linePath), changed);
    assert.deepEqual(
      await prepare(
        "SELECT rate_minor,typeof(rate_minor) AS storage_type,duration_min FROM sale_product_commission WHERE sale_product_id=?",
        item,
      ).first(),
      { rate_minor: 500, storage_type: "integer", duration_min: 60 },
    );
    const cleared = await put([], 200, changed.revision);
    assert.deepEqual(cleared.commissions, []);
    assert.deepEqual(await send(f.token, controlPath), cleared);

    const group = "commission-massage-room";
    const table = "commission-massage-bed";
    await prepare(
      "INSERT INTO table_groups(id,business_id,branch_id,name) VALUES (?,?,?,'Treatment room')",
      group,
      f.business,
      f.branch,
    ).run();
    await prepare(
      `INSERT INTO restaurant_tables(id,business_id,branch_id,group_id,code,label,public_token)
      VALUES (?,?,?,?,'SPA-1','Massage bed',?)`,
      table,
      f.business,
      f.branch,
      group,
      randomUUID(),
    ).run();
    const dining = await start(
      await f.profile("Spa rooms", {
        table_mode: "optional",
        table_group_ids: [group],
      }),
      f.discovery,
    );
    const sourceId = randomUUID();
    const destinationId = randomUUID();
    const source = await write(dining, `/sales/${sourceId}/submit`, {
      lines: [f.line],
    });
    const sourcePath = `${registerApi}/sales/${sourceId}/products/${source.lines[0].id}/commissions`;
    const assigned = await send(dining, sourcePath, "PUT", {
      revision: source.revision,
      commissions: [standard],
    });
    const destination = await write(dining, `/sales/${destinationId}/submit`, {
      table_id: table,
      lines: [f.line],
    });
    const mergedKey = "merged-sale-commission";
    const merged = await write(
      dining,
      `/sales/${destinationId}/submit`,
      {
        table_id: table,
        merge_bill: true,
        merge_source_id: sourceId,
        merge_source_revision: assigned.revision,
        merge_line_keys: { [mergedKey]: source.lines[0].line_key },
        lines: [
          { ...f.line, line_key: destination.lines[0].line_key },
          { ...f.line, line_key: mergedKey },
        ],
      },
      200,
    );
    const mergedProduct = merged.lines.find(
      (line) => line.line_key === mergedKey,
    );
    const mergedPath = `${registerApi}/sales/${destinationId}/products/${mergedProduct.id}/commissions`;
    assert.deepEqual((await send(dining, mergedPath)).commissions, [standard]);
    assert.equal(
      (await read(dining, `/sales/${sourceId}`)).status,
      "cancelled",
    );
    const disable = { revision: profileRow.revision, allowPosAssignment: false };
    await send(f.token, `${employeeApi}/${therapist.id}`, "PATCH", disable);
    const mergedSnapshot = await send(dining, mergedPath);
    assert.deepEqual(mergedSnapshot.commissions, [standard]);
    const { duration_min: _duration, ...legacyCommission } = standard;
    const update = { revision: mergedSnapshot.revision, commissions: [legacyCommission] };
    const kept = await send(dining, mergedPath, "PUT", update);
    assert.deepEqual(kept.commissions, [standard]);
    for (const [auth, prefix] of [[dining, registerApi], [f.token, adminApi]]) {
      const path = `${prefix}/sales/${destinationId}/products/${mergedProduct.id}/commissions`;
      await send(auth, path, "PUT", {
        revision: kept.revision, commissions: [{ ...standard, rate: 500 }],
      }, 400);
    }
  });
  test("Required employee commissions settle atomically on new and printed bills", async () => {
    const f = await fixture("required-service-commission");
    await prepare(
      "UPDATE businesses SET business_type='Spa & Massage',business_type_group='health_beauty' WHERE id=?",
      f.business,
    ).run();
    const token = await start(await f.profile("Service counter"), f.discovery);
    const register = async (path, method, body, expected) =>
      status(await request(registerApi + path, token, method, body, randomUUID()), expected);
    const createEmployee = (name, branchIds, allowPosAssignment, gender) =>
      request(employeeApi, f.token, "POST", {
        employeeCode: name, employeeName: name, gender, branchIds, primaryBranchId: branchIds[0], allowPosAssignment,
      }, randomUUID()).then(response => status(response, 201));
    const main = await prepare(
      "SELECT id FROM branches WHERE business_id=? AND is_default=1", f.business,
    ).first("id");
    const [first, second, outside, disabled, absent, unmarked, priorAttendance, dayOff, elsewhere, shiftDayOff, onLeave] = await Promise.all([
      createEmployee("First therapist", [f.branch], true, "female"),
      createEmployee("Second therapist", [f.branch], false),
      createEmployee("Other branch therapist", [main], true),
      createEmployee("Receptionist", [f.branch]),
      createEmployee("Absent therapist", [f.branch], true),
      createEmployee("Unmarked therapist", [f.branch], true),
      createEmployee("Unscheduled therapist", [f.branch], true),
      createEmployee("Day off therapist", [f.branch], true),
      createEmployee("Multi-branch therapist", [f.branch, main], true),
      createEmployee("Shift day off therapist", [f.branch], true),
      createEmployee("Therapist on leave", [f.branch], true),
    ]);
    const editEmployee = (id, body) => request(
      `${employeeApi}/${id}`, f.token, "PATCH", body,
    ).then(response => status(response, 200));
    const enabled = await editEmployee(second.id, { revision: second.revision, allowPosAssignment: true });
    await editEmployee(second.id, { revision: enabled.revision, note: "Updated profile" });
    const directory = await status(await request(employeeApi, f.token), 200);
    assert.equal(directory.employees.find(row => row.id === second.id).allowPosAssignment, true);
    assert.equal(directory.employees.find(row => row.id === disabled.id).allowPosAssignment, false);
    await prepare("UPDATE products SET require_select_employee=1 WHERE id=?", f.product).run();
    const current = (await read(token, "/context")).local_date;
    const markAttendance = async (employee, branch, mark, {
      recorded = 1, workDate = current, dayOff = 0, shiftOff = 0, otherMark, otherShiftOff = shiftOff,
    } = {}) => {
      const id = randomUUID();
      await prepare(
        "INSERT INTO attendance(id,business_id,employee_id,branch_id,work_date,day_off,revision) VALUES (?,?,?,?,?,?,?)",
        id, f.business, employee.id, branch, workDate, dayOff, randomUUID(),
      ).run();
      if (dayOff) return;
      const insertShift = (shiftId, status, dayOff) => prepare(
        "INSERT INTO attendance_shift(id,business_id,attendance_id,shift_id,shift_name,scheduled_start_at,scheduled_end_at,status,is_recorded,day_off) VALUES (?,?,?,?,?,?,?,?,?,?)",
        randomUUID(), f.business, id, shiftId, "Service",
        workDate + "T08:00:00Z", workDate + "T17:00:00Z", status, recorded, dayOff,
      ).run();
      await insertShift("shift", mark, shiftOff);
      if (otherMark) await insertShift("another-shift", otherMark, otherShiftOff);
    };
    const yesterday = new Date(Date.parse(current) - 86_400_000).toISOString().slice(0, 10);
    await Promise.all([
      markAttendance(first, f.branch, "present", { otherMark: "absent", otherShiftOff: 1 }),
      markAttendance(second, f.branch, "present"),
      markAttendance(disabled, f.branch, "absent"),
      markAttendance(outside, main, "absent"),
      markAttendance(absent, f.branch, "absent", { otherMark: "absent", otherShiftOff: 1 }),
      markAttendance(unmarked, f.branch, "absent", { recorded: 0 }),
      markAttendance(priorAttendance, f.branch, "absent", { workDate: yesterday }),
      markAttendance(dayOff, f.branch, "absent", { dayOff: 1 }),
      markAttendance(elsewhere, main, "present"),
      markAttendance(shiftDayOff, f.branch, "absent", { shiftOff: 1 }),
      markAttendance(onLeave, f.branch, "absent"),
    ]);
    const leaveId = randomUUID();
    await prepare(
      `INSERT INTO leave_request(id,business_id,employee_id,scope,from_date,to_date,shift_id,shift_name,status,revision)
       VALUES (?,?,?,'shift',?,?,'shift','Service','approved',?)`,
      leaveId, f.business, onLeave.id, current, current, randomUUID(),
    ).run();
    await prepare(
      "INSERT INTO leave_request_branches(business_id,leave_request_id,branch_id) VALUES (?,?,?)",
      f.business, leaveId, f.branch,
    ).run();
    const rosterIds = roster => roster.employees.map(row => row.id);
    const context = await read(token, "/context");
    assert.equal(context.employee_assignment.branch_id, f.branch);
    assert.equal(context.employee_assignment.work_date, current);
    const eligible = [first.id, second.id, unmarked.id, priorAttendance.id];
    assert.deepEqual(rosterIds(context.employee_assignment), eligible);
    const availableBoard = await read(token, "/therapists");
    assert.equal(availableBoard.work_date, current);
    assert.equal(availableBoard.absent_today, 1);
    assert.equal(availableBoard.absent_or_day_off_today, 3);
    assert.deepEqual(availableBoard.therapists.map(row => row.id), eligible);
    assert.equal(availableBoard.therapists.find(row => row.id === first.id).gender, "female");
    assert.equal(availableBoard.therapists.find(row => row.id === unmarked.id).gender, null);
    assert.ok(availableBoard.therapists.every(row => row.assignments.length === 0));
    assert.deepEqual(context.employee_assignment.employees.map(row => row.attendance_status), [
      "present", "present", "unrecorded", "unrecorded",
    ]);
    assert.equal(context.employee_assignment.employees[0].allow_pos_assignment, 1);
    assert.equal((await request(registerApi + "/employee-assignments/" + first.id + "/photo", token)).status, 204);
    const image = Buffer.from(
      "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+apewAAAAASUVORK5CYII=",
      "base64",
    );
    await status(await runtime().dispatchFetch(
      "http://localhost" + employeeApi + "/" + first.id + "/photo?revision=" + first.revision,
      { method: "PUT", headers: { authorization: "Bearer " + f.token, "content-type": "image/png" }, body: image },
    ), 200);
    const photo = await request(registerApi + "/employee-assignments/" + first.id + "/photo", token);
    assert.equal(photo.status, 200);
    assert.equal(photo.headers.get("cache-control"), "private, no-store");
    assert.deepEqual(Buffer.from(await photo.arrayBuffer()), image);
    assert.equal((await read(token, "/employee-assignments")).employees[0].has_photo, true);
    for (const available of [unmarked, priorAttendance])
      assert.equal((await request(registerApi + "/employee-assignments/" + available.id + "/photo", token)).status, 204);
    for (const unavailable of [disabled, outside, absent, dayOff, elsewhere])
      assert.equal((await request(registerApi + "/employee-assignments/" + unavailable.id + "/photo", token)).status, 404);

    const rate = (employee, type = "standard_rate", amount = 425, note = null) => ({
      employee_id: employee.id, rate_type: type, rate: amount,
      duration_min: type === "standard_rate" ? 60 : 30, note,
    });
    const commissions = [rate(first, "standard_rate", 425, "Room 1"), rate(second, "ot_rate", 130)];
    const busyBill = randomUUID();
    const opened = await register("/sales/" + busyBill + "/submit", "POST", {
      lines: [{ ...f.line, line_key: "busy-service", commissions: [commissions[0]] }],
    }, 201);
    assert.deepEqual(rosterIds(await read(token, "/employee-assignments")), eligible.slice(1));
    const editing = "/employee-assignments?sale_id=" + busyBill;
    assert.deepEqual(rosterIds(await read(token, editing + "&line_key=busy-service")), eligible);
    assert.deepEqual(rosterIds(await read(token, editing + "&line_key=other-service")), eligible.slice(1));
    await register("/sales/" + busyBill + "/cancel", "POST", {
      revision: opened.revision, reason: "Service cancelled",
    }, 200);
    assert.deepEqual(rosterIds(await read(token, "/employee-assignments")), eligible);
    const id = randomUUID();
    const draft = { lines: [{ ...f.line, line_key: "massage" }] };
    const held = await write(token, `/sales/${id}/submit`, draft);
    const settlement = { payments: [f.tender(held.total_minor)] };
    const settle = (rows, expected) => register(
      `/sales/${id}/submit`, "POST", {
        hosted_revision: held.revision,
        expected_total_minor: held.total_minor,
        lines: [{ ...draft.lines[0], commissions: rows }],
        settlement,
      }, expected,
    );

    assert.equal((await settle([], 409)).code, "EMPLOYEE_ASSIGNMENT_REQUIRED");
    await settle([rate(outside)], 400);
    await settle([rate(disabled)], 400);
    const pending = await read(token, `/sales/${id}`);
    assert.equal(pending.status, "submitted");
    assert.equal(pending.revision, held.revision);
    assert.deepEqual(pending.lines[0].commissions, []);
    const paid = await settle(commissions, 200);
    assert.equal(paid.status, "paid");
    assert.equal(paid.lines[0].require_select_employee, 1);
    assert.equal(paid.lines[0].commissions.find(row => row.employee_id === first.id).employee_name, "First therapist");
    const stored = await prepare(
      "SELECT branch_id,employee_id,rate_type,rate_minor,duration_min,note FROM sale_product_commission WHERE sale_product_id=? ORDER BY rate_type DESC",
      paid.lines[0].id,
    ).all();
    assert.deepEqual(stored.results, commissions.map(({ rate, ...row }) => ({ branch_id: f.branch, ...row, rate_minor: rate })));

    const printedId = randomUUID();
    const printed = await register(`/sales/${printedId}/submit`, "POST", {
      request_bill: true,
      lines: [{ ...f.line, line_key: "printed-service" }],
    }, 201);
    const close = (update, expected) => register(`/sales/${printedId}/checkout`, "POST", {
      revision: printed.revision,
      expected_total_minor: printed.total_minor,
      payments: [f.tender(printed.total_minor)],
      ...(update ? { commission_lines: [{ line_key: "printed-service", commissions: update }] } : {}),
    }, expected);
    assert.equal((await close(undefined, 409)).code, "EMPLOYEE_ASSIGNMENT_REQUIRED");
    await close([rate(disabled)], 400);
    const closed = await close([commissions[1]], 200);
    assert.equal(closed.status, "paid");
    assert.deepEqual(closed.lines[0].commissions, [{ ...commissions[1], employee_name: "Second therapist" }]);

    const walkInId = randomUUID();
    const walkIn = await register(`/sales/${walkInId}/submit`, "POST", {
      lines: [{ ...f.line, commissions: [...commissions, rate(first, "ot_rate", 75)] }],
      settlement,
    }, 201);
    assert.equal(walkIn.status, "paid");
    assert.equal(walkIn.lines[0].commissions.length, 3);
    const settledBoard = await read(token, "/therapists");
    const today = employee => {
      const { completed_today, served_minutes_today, earned_today } = settledBoard.therapists.find(row => row.id === employee.id);
      return [completed_today, served_minutes_today, earned_today];
    };
    assert.deepEqual(today(first), [2, 120, { USD: 925 }]);
    assert.deepEqual(today(second), [3, 90, { USD: 390 }]);
    const commissionDetailPath = "/therapists/" + first.id + "/commissions";
    const detail = await read(token, commissionDetailPath);
    assert.equal(detail.work_date, current);
    assert.equal(detail.branch_id, f.branch);
    assert.equal(detail.employee_id, first.id);
    assert.equal(detail.working_day_id, null);
    assert.equal(detail.commissions.length, 3);
    assert.deepEqual(detail.commissions.filter(row => row.rate_type === "standard_rate").map(row => row.rate_minor), [425, 425]);
    const [overtimeDetail] = detail.commissions.filter(row => row.rate_type === "ot_rate");
    assert.deepEqual(overtimeDetail, {
      line_id: walkIn.lines[0].id, product_name: walkIn.lines[0].product_name,
      duration_min: 30, service_duration_min: 60,
      rate_type: "ot_rate", rate_minor: 75, currency: "USD",
    });
    await read(token, "/therapists/" + disabled.id + "/commissions", 404);
    assert.ok(settledBoard.therapists.every(row => row.assignments.length === 0));

    const dayToken = await start(await f.profile("Working day therapist register", {
      working_day_enabled: true, cashier_shift_enabled: false,
    }), f.discovery);
    const readBoard = (auth = dayToken, query = "") => read(auth, "/therapists" + query);
    assert.equal((await readBoard()).work_date, current);
    assert.equal((await readBoard()).active_working_day, false);
    const day = await write(dayToken, "/working-days", {});
    await prepare(
      "UPDATE working_days SET business_date=?,opened_at=? WHERE id=?",
      yesterday, yesterday + "T16:59:00Z", day.id,
    ).run();

    const overnight = await write(dayToken, "/sales/" + randomUUID() + "/submit", {
      lines: [{ ...f.line, commissions: [rate(first)] }],
      posting_date: current,
      settlement,
    });
    assert.equal(overnight.working_day_id, day.id);
    assert.equal(overnight.business_date, current);
    const activeBoard = await readBoard();
    assert.equal(activeBoard.work_date, yesterday);
    assert.equal(activeBoard.active_working_day, true);
    assert.equal(activeBoard.absent_or_day_off_today, 1);
    assert.ok(!activeBoard.therapists.some(row => row.id === priorAttendance.id));
    const overnightFirst = activeBoard.therapists.find(row => row.id === first.id);
    assert.equal(overnightFirst.completed_today, 1);
    assert.deepEqual(overnightFirst.earned_today, { USD: 425 });
    const overnightDetail = await read(dayToken, commissionDetailPath);
    assert.equal(overnightDetail.work_date, yesterday);
    assert.equal(overnightDetail.working_day_id, day.id);
    assert.deepEqual(overnightDetail.commissions.map(row => row.line_id), [overnight.lines[0].id]);

    const calendarBoard = await readBoard(token, "?working_day_date=" + yesterday + "&working_day_id=" + day.id);
    assert.equal(calendarBoard.work_date, current);
    assert.equal(calendarBoard.active_working_day, false);

    await prepare(
      "INSERT INTO pos_store_authorities(business_id,branch_id,device_id,epoch,timezone,enrolled_at,enrolled_by) VALUES (?,?,?,?,'Asia/Phnom_Penh',datetime('now'),?)",
      f.business, f.branch, "store-device", randomUUID(), f.owner,
    ).run();
    const localClosed = await readBoard(dayToken, "?working_day_date=");
    assert.equal(localClosed.work_date, current);
    assert.equal(localClosed.active_working_day, false);
    const localDay = await readBoard(dayToken, "?working_day_date=" + yesterday + "&working_day_id=" + randomUUID());
    assert.equal(localDay.work_date, yesterday);
    assert.equal(localDay.active_working_day, true);
    assert.equal(localDay.therapists.find(row => row.id === first.id).completed_today, 0);
    const storeDetail = await read(dayToken, commissionDetailPath + "?working_day_date=" + yesterday + "&working_day_id=" + day.id);
    assert.deepEqual(storeDetail, overnightDetail);
  });

}
