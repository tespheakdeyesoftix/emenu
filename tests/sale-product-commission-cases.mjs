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
    const employee = (fixture, name, branch = fixture.branch) =>
      send(
        fixture.token,
        employeeApi,
        "POST",
        {
          employeeCode: name,
          employeeName: name,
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
    await prepare(
      "UPDATE businesses SET business_type='Spa & Massage',business_type_group='health_beauty' WHERE id=?",
      f.business,
    ).run();
    const main = await prepare(
      "SELECT id FROM branches WHERE business_id=? AND is_default=1",
      f.business,
    ).first("id");
    const therapist = await employee(f, "Therapist");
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
        `INSERT INTO sale_product_commission(business_id,branch_id,sale_product_id,employee_id,rate_type,rate)
       VALUES (?,?,?,?,'standard_rate',5)`,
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
        "SELECT rate,typeof(rate) AS storage_type,duration_min FROM sale_product_commission WHERE sale_product_id=?",
        item,
      ).first(),
      { rate: 5, storage_type: "integer", duration_min: 60 },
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
    const token = await start(await f.profile("Service counter"), f.discovery);
    const register = async (path, method, body, expected) =>
      status(await request(registerApi + path, token, method, body, randomUUID()), expected);
    const createEmployee = (name, branchIds, allowPosAssignment) =>
      request(employeeApi, f.token, "POST", {
        employeeCode: name, employeeName: name, branchIds, primaryBranchId: branchIds[0], allowPosAssignment,
      }, randomUUID()).then(response => status(response, 201));
    const main = await prepare(
      "SELECT id FROM branches WHERE business_id=? AND is_default=1", f.business,
    ).first("id");
    const [first, second, outside, disabled, absent, unmarked, priorAttendance, dayOff, elsewhere] = await Promise.all([
      createEmployee("First therapist", [f.branch], true),
      createEmployee("Second therapist", [f.branch], false),
      createEmployee("Other branch therapist", [main], true),
      createEmployee("Receptionist", [f.branch]),
      createEmployee("Absent therapist", [f.branch], true),
      createEmployee("Unmarked therapist", [f.branch], true),
      createEmployee("Unscheduled therapist", [f.branch], true),
      createEmployee("Day off therapist", [f.branch], true),
      createEmployee("Multi-branch therapist", [f.branch, main], true),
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
    const markAttendance = async (employee, branch, mark, { recorded = 1, workDate = current, dayOff = 0 } = {}) => {
      const id = randomUUID();
      await prepare(
        "INSERT INTO attendance(id,business_id,employee_id,branch_id,work_date,day_off,revision) VALUES (?,?,?,?,?,?,?)",
        id, f.business, employee.id, branch, workDate, dayOff, randomUUID(),
      ).run();
      if (dayOff) return;
      await prepare(
        "INSERT INTO attendance_shift(id,business_id,attendance_id,shift_id,shift_name,scheduled_start_at,scheduled_end_at,status,is_recorded) VALUES (?,?,?,?,?,?,?,?,?)",
        randomUUID(), f.business, id, "shift", "Service",
        workDate + "T08:00:00Z", workDate + "T17:00:00Z", mark, recorded,
      ).run();
    };
    const yesterday = new Date(Date.parse(current) - 86_400_000).toISOString().slice(0, 10);
    await Promise.all([
      markAttendance(first, f.branch, "present"),
      markAttendance(second, f.branch, "present"),
      markAttendance(disabled, f.branch, "present"),
      markAttendance(outside, main, "present"),
      markAttendance(absent, f.branch, "absent"),
      markAttendance(unmarked, f.branch, "absent", { recorded: 0 }),
      markAttendance(priorAttendance, f.branch, "absent", { workDate: yesterday }),
      markAttendance(dayOff, f.branch, "absent", { dayOff: 1 }),
      markAttendance(elsewhere, main, "present"),
    ]);
    const rosterIds = roster => roster.employees.map(row => row.id);
    const context = await read(token, "/context");
    assert.equal(context.employee_assignment.branch_id, f.branch);
    assert.equal(context.employee_assignment.work_date, current);
    const eligible = [first.id, second.id, unmarked.id, priorAttendance.id];
    assert.deepEqual(rosterIds(context.employee_assignment), eligible);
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
      "SELECT branch_id,employee_id,rate_type,rate,duration_min,note FROM sale_product_commission WHERE sale_product_id=? ORDER BY rate_type DESC",
      paid.lines[0].id,
    ).all();
    assert.deepEqual(stored.results, commissions.map(row => ({ branch_id: f.branch, ...row, rate: row.rate / 100 })));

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
      lines: [{ ...f.line, commissions }],
      settlement,
    }, 201);
    assert.equal(walkIn.status, "paid");
    assert.equal(walkIn.lines[0].commissions.length, 2);
  });

}
