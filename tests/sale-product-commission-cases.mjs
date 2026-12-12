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
  test("Backend sale item assignments save commissions and inherited service durations atomically", async () => {
    const f = await fixture("admin-sale-assigned-service");
    const base = "/api/admin/pos/sales";
    const send = async (path, method = "GET", body, expected = 200, token = f.token, key = randomUUID()) =>
      status(await request(path, token, method, body, key), expected);
    const createEmployee = async (fixture, code, enabled = true) => send("/api/admin/employees", "POST", {
      employeeCode: code, employeeName: code, branchIds: [fixture.branch], allowPosAssignment: enabled,
    }, 201, fixture.token);
    const employee = await createEmployee(f, "Assigned therapist");
    const disabled = await createEmployee(f, "Disabled therapist", false);
    const foreign = await fixture("admin-sale-foreign-employee");
    const foreignEmployee = await createEmployee(foreign, "Foreign therapist");
    const portions = [
      { id: "service-normal", label: "", labelEn: "Normal", priceCents: 15, durationMin: null },
      { id: "service-long", label: "", labelEn: "90 minutes", priceCents: 20, durationMin: 90 },
    ];
    await prepare("UPDATE products SET require_select_employee=1,service_duration_min=60,portions_json=? WHERE id=?",
      JSON.stringify(portions), f.product).run();
    const branchRates = { currency: 'USD', standard_rates: [{ label: '60-minute service', duration_min: 60, rate_minor: 300 }],
      overtime_rates: [{ label: '30-minute overtime', duration_min: 30, rate_minor: 200 }] };
    await prepare('UPDATE branches SET spa_commission_settings_json=? WHERE business_id=? AND id=?', JSON.stringify(branchRates), f.business, f.branch).run();
    const context = await send(base + "/form-context?branch_id=" + f.branch);
    assert.deepEqual(context.commission_rates, branchRates);
    const otherBranch = await prepare('SELECT id FROM branches WHERE business_id=? AND id<>? LIMIT 1', f.business, f.branch).first('id');
    const otherContext = await send(base + '/form-context?branch_id=' + otherBranch);
    assert.deepEqual(otherContext.commission_rates.standard_rates, []);
    assert.deepEqual(otherContext.commission_rates.overtime_rates, []);
    const options = await send(base + "/form-options");
    const customer = options.customers.find(row => row.is_walk_in);
    const line = { ...f.line, line_key: "backend-service", portion_id: "service-long",
      commissions: [{ employee_id: employee.id, rate_type: "standard_rate", rate: 425 }] };
    const body = { branch_id: f.branch, customer_id: customer.id, sale_type: "take_away", posting_date: context.business_date,
      apply_tax: false, lines: [line], payments: [] };
    const employeesPath = base + "/assignment-employees?branch_id=" + f.branch;
    const choices = (await send(employeesPath + "&query=Assigned")).employees;
    assert.deepEqual(choices.map(row => row.id), [employee.id]);
    assert.ok(!(await send(employeesPath)).employees.some(row => [disabled.id, foreignEmployee.id].includes(row.id)));
    assert.equal((await send(employeesPath + "&query=Assigned%25")).employees.length, 0);
    await send(base + "/assignment-employees?branch_id=" + foreign.branch, "GET", undefined, 404);
    const saved = await send(base, "POST", body, 201);
    const savedLine = saved.lines[0];
    assert.equal(savedLine.service_duration_min, 90);
    assert.equal(savedLine.portion_name, "90 minutes");
    assert.equal(savedLine.require_select_employee, 1);
    assert.deepEqual(savedLine.commissions, [{ employee_id: employee.id, employee_name: "Assigned therapist",
      rate_type: "standard_rate", rate: 425, duration_min: 90, note: null }]);
    assert.deepEqual(await prepare("SELECT l.service_duration_min,c.duration_min,c.rate_minor FROM sale_products l JOIN sale_product_commission c ON c.sale_product_id=l.id WHERE l.id=?", savedLine.id).first(),
      { service_duration_min: 90, duration_min: 90, rate_minor: 425 });
    const path = base + "/" + saved.id + "/form";
    for (const badEmployee of [disabled.id, foreignEmployee.id])
      await send(path, "PATCH", { ...body, revision: saved.revision, lines: [{ ...line, commissions: [{ ...line.commissions[0], employee_id: badEmployee }] }] }, 400);
    assert.equal((await send(path)).revision, saved.revision);
    const updated = await send(path, "PATCH", { ...body, revision: saved.revision, lines: [{ ...line, portion_id: "service-normal",
      commissions: [{ employee_id: employee.id, rate_type: "ot_rate", rate: 500 }] }] });
    assert.equal(updated.lines[0].service_duration_min, 60, "portion without duration inherits product duration");
    assert.equal(updated.lines[0].commissions[0].duration_min, 60);
    assert.equal(updated.lines[0].commissions[0].rate_type, "ot_rate");
    const { commissions: _commissions, ...legacyLine } = { ...line, portion_id: "service-normal" };
    const retained = await send(path, "PATCH", { ...body, revision: updated.revision, lines: [legacyLine] });
    assert.equal(retained.lines[0].commissions[0].rate, 500, "omitted assignments retain saved commission");
    const quote = await send(base + "/quote?branch_id=" + f.branch, "POST", body);
    const payment = { id: randomUUID(), ...f.tender(quote.totals.payable_minor), payment_date: context.business_date };
    await send(base, "POST", { ...body, lines: [{ ...line, commissions: [] }], payments: [payment] }, 409);
    const paid = await send(base, "POST", { ...body, payments: [payment] }, 201);
    assert.equal(paid.status, "paid");
    assert.equal(paid.lines[0].commissions[0].duration_min, 90);
    const cleared = await send(path, "PATCH", { ...body, revision: retained.revision, lines: [{ ...line, commissions: [] }] });
    assert.deepEqual(cleared.lines[0].commissions, []);
    await prepare('UPDATE businesses SET currency=\'KHR\',secondary_exchange_rate=0.00025 WHERE id=?', f.business).run();
    const converted = await send(base + '/form-context?branch_id=' + f.branch);
    assert.equal(converted.commission_rates.currency, 'KHR');
    assert.equal(converted.commission_rates.standard_rates[0].rate_minor, 12000);
    assert.equal(converted.commission_rates.overtime_rates[0].rate_minor, 8000);
  });

  const employeeApi = "/api/admin/employees";
  const adminApi = "/api/admin/pos";
  const registerApi = "/api/integrations/pos/v1";
  test("Employee Commission Summary reconciles discounted service revenue and finalized payroll", async () => {
    const f = await fixture("employee-commission-summary");
    const profile = await f.profile("Service commissions", {
      tax_rules: [{ id: "commission-vat", tax_name: "VAT", tax_mode: "exclusive", tax_1_name: "VAT",
        tax_1_rate: 10, calculate_tax_1_after_discount: true,
        tax_2_name: "Tax 2", tax_2_rate: 0, calculate_tax_2_after_adding_tax_1: false, calculate_tax_2_after_discount: true,
        tax_3_name: "Tax 3", tax_3_rate: 0, calculate_tax_3_after_adding_tax_1: false, calculate_tax_3_after_adding_tax_2: false,
        calculate_tax_3_after_discount: true }],
      default_tax_rule_id: "commission-vat",
    });
    const token = await start(profile, f.discovery);
    const send = async (path, method = "GET", body, expected = 200, admin = f.token) =>
      status(await request(path, admin, method, body, randomUUID()), expected);
    const employee = (name) => send(employeeApi, "POST", {
      employeeCode: name, employeeName: name, branchIds: [f.branch],
      allowPosAssignment: true, basicSalary: 100, basicSalaryCurrency: "USD",
    }, 201);
    const first = await employee("Commission-A");
    const second = await employee("Commission-B");
    await prepare("UPDATE products SET allow_discount=1,service_duration_min=60,portions_json=? WHERE id=?",
      JSON.stringify([{ id: "commission-hour", labelEn: "One hour", label: "", priceCents: 2, durationMin: 60 }]), f.product
    ).run();
    const commission = (who, type, rate, duration) =>
      ({ employee_id: who.id, rate_type: type, rate, duration_min: duration });
    async function sale(commissions, lineCount = 1) {
      const draft = await write(token, "/sales", {
        lines: Array.from({ length: lineCount }, () => ({ ...f.line, line_key: randomUUID(), portion_id: "commission-hour", commissions })),
        bill_discount: { amount_minor: 25, note: "Service promotion" },
      });
      return write(token, `/sales/${draft.id}/checkout`, {
        revision: draft.revision, expected_total_minor: draft.total_minor, payments: [f.tender(draft.total_minor)],
      }, 200);
    }
    const paid = await sale([
      commission(first, "standard_rate", 425, 60), commission(first, "ot_rate", 100, 20),
      commission(second, "standard_rate", 300, 60),
    ]);
    assert.ok(paid.discount_minor > 0 && paid.tax_minor > 0);
    const day = paid.business_date;
    const path = `${employeeApi}/reports/commission-summary`;
    const kpis = (admin = f.token, expected = 200) => send(
      `${path}/employee-kpis?${new URLSearchParams({ employeeId: first.id })}`,
      "GET", undefined, expected, admin,
    );
    const report = (branch = f.branch, admin = f.token) => send(
      `${path}?from=${day}&to=${day}&branchId=${branch}`, "GET", undefined, 200, admin,
    );
    const details = (rate = "all", page = 1, admin = f.token, sort = {}) => send(
      `${path}/details?${new URLSearchParams({ from: day, to: day, branchId: f.branch, employeeId: first.id, rate, page, ...sort })}`,
      "GET", undefined, 200, admin,
    );
    const pending = await report();
    const employeeTotals = { standardMinor: 425, otMinor: 100 };
    assert.deepEqual(await kpis(), {
      currency: "USD", date: day, monthStart: `${day.slice(0, 7)}-01`,
      today: employeeTotals, monthToDate: employeeTotals, unpaid: employeeTotals,
    });
    assert.deepEqual(pending.totals, {
      employees: 2, sessions: 2, minutes: 120, standard_minor: 725, overtime_minor: 100,
      commission_minor: 825, service_minor: paid.total_minor, included_minor: 0, pending_minor: 825,
    });
    const row = pending.rows.find(({ id }) => id === first.id);
    assert.equal(row.sessions, 1);
    assert.equal(row.minutes, 60);
    assert.equal(row.commission_minor, 525);
    assert.equal(pending.rows.reduce((sum, row) => sum + row.service_minor, 0), paid.total_minor);
    assert.equal(pending.chart[0].period, day);
    assert.equal(pending.chart[0].commission_minor, 825);
    const initialDetails = await details();
    assert.equal(initialDetails.total, 2);
    assert.deepEqual(initialDetails.rows.map(({ rate, minutes, commissionMinor, included }) => [rate, minutes, commissionMinor, included]), [
      ["standard_rate", 60, 425, false], ["ot_rate", 20, 100, false],
    ]);
    assert.ok(initialDetails.rows.every(detail =>
      detail.service === paid.lines[0].product_name && detail.portion === "One hour" && detail.serviceMinor === row.service_minor));
    assert.equal((await details("ot_rate")).rows[0].commissionMinor, 100);
    const noSales = await send(`${path}?from=2024-01-01&to=2024-01-31`);
    assert.deepEqual(noSales.rows, []);
    const payroll = await send(`${employeeApi}/payroll`, "POST", { month: day.slice(0, 7), branchId: f.branch });
    assert.equal((await report()).totals.pending_minor, 825, "draft payroll does not issue commission");
    let revision = payroll.run.revision;
    for (const action of ["submit", "approve", "finalize"])
      revision = (await send(`${employeeApi}/payroll/${payroll.run.id}/${action}`, "POST", { revision })).run.revision;
    const included = await report();
    assert.deepEqual((await kpis()).today, employeeTotals);
    assert.deepEqual((await kpis()).unpaid, employeeTotals);
    assert.equal(included.totals.included_minor, 825);
    assert.equal(included.totals.pending_minor, 0);
    assert.equal(included.totals.service_minor, paid.total_minor);
    assert.ok((await details()).rows.every(({ included }) => included));
    const payslipIds = [payroll.payslips.find(({ employeeId }) => employeeId === first.id).id];
    const payments = `${employeeApi}/payroll/${payroll.run.id}/payments`;
    await send(payments, "POST", { payslipIds, paidOn: day, method: "cash" });
    const settledKpis = await kpis();
    const noCommission = { standardMinor: 0, otMinor: 0 };
    assert.deepEqual(settledKpis.today, employeeTotals);
    assert.deepEqual(settledKpis.monthToDate, employeeTotals);
    assert.deepEqual(settledKpis.unpaid, noCommission);
    await send(payments, "DELETE", {
      payslipIds, revision, requestId: "commission-kpi-cancel-payment", note: "Correct test payment",
    });
    assert.deepEqual((await kpis()).unpaid, employeeTotals);
    const refunded = await write(token, `/sales/${paid.id}/reverse`, { reason: "Refund after payroll" });
    assert.equal(refunded.reverses_sale_id, paid.id);
    const afterRefund = await report();
    assert.deepEqual((await kpis()).today, employeeTotals);
    assert.deepEqual((await kpis()).unpaid, employeeTotals);
    assert.equal(afterRefund.totals.service_minor, 0);
    assert.equal(afterRefund.totals.sessions, 0);
    assert.equal(afterRefund.totals.included_minor, 825, "refunding a sale preserves the amount already included in payroll");
    assert.equal((await details("standard_rate")).rows[0].serviceMinor, 0);

    const manager = "commission-summary-manager";
    await account(manager, f.business, "manager");
    const managerToken = await adminLogin(manager);
    await send(`${path}/options`, "GET", undefined, 403, managerToken);
    await kpis(managerToken, 403);
    await prepare("UPDATE users SET permissions=? WHERE id=?", JSON.stringify({ allow_prepare_payroll: true }), manager).run();
    await prepare("UPDATE memberships SET branch_access_restricted=1 WHERE business_id=? AND user_id=?", f.business, manager).run();
    const main = await prepare("SELECT id FROM branches WHERE business_id=? AND is_default=1", f.business).first("id");
    await prepare("INSERT INTO user_branch_grants(business_id,user_id,branch_id) VALUES (?,?,?)", f.business, manager, main).run();
    assert.deepEqual((await report(f.branch, managerToken)).rows, []);
    const restrictedKpis = await kpis(managerToken);
    assert.deepEqual(restrictedKpis.monthToDate, noCommission);
    assert.deepEqual(restrictedKpis.unpaid, noCommission);
    assert.deepEqual((await details("all", 1, managerToken)).rows, []);
    const options = await send(`${path}/options`, "GET", undefined, 200, managerToken);
    assert.deepEqual(options.branches.map(({ id }) => id), [main]);
    const newer = await sale([commission(first, "standard_rate", 120, 60)], 21);
    assert.deepEqual((await kpis()).unpaid, { standardMinor: 425 + 21 * 120, otMinor: 100 });
    const olderTime = `${day}T02:00:00.000Z`;
    const newerTime = `${day}T02:00:01.000Z`;
    await prepare("UPDATE sales SET created_at=CASE id WHEN ? THEN ? ELSE ? END WHERE id IN (?,?)",
      paid.id, olderTime, newerTime, paid.id, newer.id).run();
    const firstPage = await details();
    const secondPage = await details("all", 2);
    assert.equal(firstPage.total, 23);
    assert.equal(firstPage.pages, 2);
    assert.equal(firstPage.rows.length, 20);
    assert.equal(secondPage.rows.length, 3);
    assert.equal(new Set([...firstPage.rows, ...secondPage.rows].map(({ id }) => id)).size, 23);
    assert.deepEqual(firstPage.rows.slice(0, 3).map(({ createdAt }) => createdAt), [olderTime, olderTime, newerTime]);
    assert.ok(secondPage.rows.every(({ createdAt }) => createdAt === newerTime));
    const by = (sortBy, sortDir, page = 1) => details("all", page, f.token, { sortBy, sortDir });
    assert.ok((await by("createdAt", "desc")).rows.every(({ createdAt }) => createdAt === newerTime));
    assert.equal((await by("minutes", "asc")).rows[0].minutes, 20);
    assert.equal((await by("minutes", "desc", 2)).rows.at(-1).minutes, 20);
    assert.equal((await by("rate", "desc")).rows[0].rate, "ot_rate");
    assert.ok((await by("included", "desc")).rows[0].included);
    assert.equal((await by("service", "asc")).total, 23);
    assert.equal((await by("portion", "asc")).total, 23);
    assert.deepEqual((await by("commissionMinor", "asc", 2)).rows.map(({ commissionMinor }) => commissionMinor), [120, 120, 425]);
    assert.equal((await by("commissionMinor", "desc")).rows[0].commissionMinor, 425);
    assert.ok((await by("serviceMinor", "asc")).rows.slice(0, 2).every(({ serviceMinor }) => serviceMinor === 0));
    assert.ok((await by("serviceMinor", "desc")).rows.every(({ serviceMinor }) => serviceMinor > 0));
    assert.deepEqual((await details("all", 1, managerToken, { sortBy: "commissionMinor" })).rows, []);
    assert.equal((await details("all", 100)).page, 2);
    assert.equal((await details("standard_rate")).total, 22);
    assert.equal((await details("ot_rate")).total, 1);
    const rate = Number(await prepare("SELECT secondary_exchange_rate FROM sales WHERE id=?", paid.id).first("secondary_exchange_rate"));
    await prepare("UPDATE businesses SET currency='KHR' WHERE id=?", f.business).run();
    const converted = await report();
    assert.equal(converted.currency, "KHR");
    assert.equal(converted.totals.included_minor,
      [425, 100, 300].reduce((sum, value) => sum + Math.round(value * rate / 100), 0));
    const convertedEmployee = converted.rows.find(({ id }) => id === first.id);
    const convertedKpis = await kpis();
    assert.equal(convertedKpis.currency, "KHR");
    assert.equal(convertedKpis.today.standardMinor, convertedEmployee.standard_minor);
    assert.equal(convertedKpis.today.otMinor, convertedEmployee.overtime_minor);
    const earlier = new Date(`${day}T00:00:00Z`);
    earlier.setUTCDate(earlier.getUTCDate() - 1);
    const earlierDate = earlier.toISOString().slice(0, 10);
    await prepare("UPDATE sales SET business_date=? WHERE id=?", earlierDate, paid.id).run();
    const periodTotals = await kpis();
    assert.equal(periodTotals.today.otMinor, 0);
    assert.equal(periodTotals.monthToDate.otMinor,
      earlierDate >= periodTotals.monthStart ? convertedKpis.today.otMinor : 0);
    const lastMonth = new Date(`${periodTotals.monthStart}T00:00:00Z`);
    lastMonth.setUTCDate(0);
    await prepare("UPDATE sales SET business_date=? WHERE id IN (?,?)",
      lastMonth.toISOString().slice(0, 10), paid.id, newer.id).run();
    const olderKpis = await kpis();
    assert.deepEqual(olderKpis.monthToDate, noCommission);
    assert.deepEqual(olderKpis.unpaid, convertedKpis.unpaid);
    await send(payments, "POST", { payslipIds, paidOn: day, method: "cash" });
    assert.deepEqual((await kpis()).unpaid, {
      standardMinor: olderKpis.unpaid.standardMinor - Math.round(employeeTotals.standardMinor * rate / 100),
      otMinor: 0,
    });
  });

  test("Offline therapist service timing sync preserves the original timestamps", async () => {
    const f = await fixture("offline-therapist-timing");
    await prepare(`UPDATE businesses SET business_type='Spa & Massage',business_type_group='health_beauty' WHERE id=?`, f.business).run();
    const employee = await status(await request(employeeApi, f.token, "POST", {
      employeeCode: "EMP01", employeeName: "Therapist", branchIds: [f.branch], allowPosAssignment: true,
    }, randomUUID()), 201);
    const settings = { working_day_enabled: false, cashier_shift_enabled: false };
    const profile = await f.profile("Offline service counter", settings);
    const token = await start(profile, f.discovery);
    const { local_date, employee_assignment, profile: current } = await read(token, "/context");
    assert.equal(employee_assignment.offline_employees[0].id, employee.id);
    await write(token, "/devices", {
      device_id: randomUUID(), device_name: "Offline service counter", public_key: "a".repeat(64),
    });
    const { epoch } = await write(token, "/store-authority", {});
    const saleId = randomUUID();
    const lineKey = randomUUID();
    const startedAt = new Date(Date.parse(`${local_date}T10:00:00+07:00`)).toISOString();
    const finishedAt = new Date(Date.parse(startedAt) + 1800_000).toISOString();
    await write(token, "/store-operations", {
      epoch, sequence: 1, kind: "submit_sale", resource_id: saleId, occurred_at: startedAt, settings,
      payload: {
        currency: "USD", exchange_rate: "4000", tax_mode: "disabled", tax_rate_bps: 0,
        table_mode: "disabled", customer_id: current.config.default_customer_id, customer_name: "Walk-in",
        expected_context: { business_date: local_date, working_day_id: null, shift_id: null },
        lines: [{
          ...f.line, line_key: lineKey, order_session: randomUUID(), product_name: "Massage", price_list_id: "",
          unit_price_minor: 200, subtotal_minor: 200, tax_minor: 0, total_minor: 200,
          service_duration_min: 90,
          commissions: [{ employee_id: employee.id, rate_type: "standard_rate", rate: 100, duration_min: 60 }],
        }],
        total_minor: 200, receipt: { business_name: "Spa" },
      },
    });
    const event = {
      epoch, sequence: 2, kind: "service_timing", resource_id: saleId, occurred_at: finishedAt, settings,
      payload: { line_key: lineKey, employee_id: employee.id, start: false },
    };
    const key = randomUUID();
    const finished = await write(token, "/store-operations", event, 200, key);
    assert.deepEqual(await write(token, "/store-operations", event, 200, key), finished);
    assert.equal(finished.id, saleId);
    assert.equal(finished.service_started_at, startedAt);
    assert.equal(finished.service_completed_at, finishedAt);
    assert.equal(finished.planned_duration_min, 90);
  });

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
    const adminDetail = await send(f.token, adminApi + salePath);
    assert.deepEqual(adminDetail.lines.find(line => line.id === item).commissions, [
      { employee_id: therapist.id, employee_name: 'Therapist', rate_type: 'standard_rate', rate: 425, duration_min: 60 },
      { employee_id: therapist.id, employee_name: 'Therapist', rate_type: 'ot_rate', rate: 100, duration_min: 30 },
    ]);
    await send(other.token, adminApi + salePath, 'GET', undefined, 404);
    await send(manager, adminApi + salePath, 'GET', undefined, 404);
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
    const started = await prepare(`SELECT branch_id,planned_duration_min,service_started_at,service_completed_at
      FROM sale_service_timing WHERE sale_product_id=? AND employee_id=?`)
      .bind(opened.lines[0].id, first.id).first();
    assert.equal(started.branch_id, f.branch);
    assert.equal(started.planned_duration_min, 60);
    assert.ok(Number.isFinite(Date.parse(started.service_started_at)));
    assert.equal(started.service_completed_at, null);
    const busyBoard = await read(token, "/therapists");
    const running = busyBoard.therapists.find(row => row.id === first.id).assignments[0];
    assert.equal(running.service_started_at, started.service_started_at);
    assert.equal(running.planned_duration_min, 60);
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
