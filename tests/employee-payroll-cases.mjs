export async function seedLegacyPayroll(db, prepare) {
  await db.batch([
    prepare(`INSERT INTO employee(id,business_id,employee_code,employee_name,primary_branch_id,revision)
      SELECT 'legacy-payroll-employee','cafe','LEG-PAY','Legacy payroll employee',id,'legacy-revision'
      FROM branches WHERE business_id='cafe' AND is_default=1`),
    prepare(`INSERT INTO employee_branches(business_id,employee_id,branch_id)
      SELECT business_id,id,primary_branch_id FROM employee WHERE id='legacy-payroll-employee'`),
    prepare(`INSERT INTO payroll_component(business_id,code,label,direction,sort_position) VALUES
      ('cafe','STANDARD_COMMISSION','Standard commission','earning',2),
      ('cafe','OT_COMMISSION','OT commission','earning',3),
      ('cafe','BASIC_SALARY','Basic salary','earning',1)`),
    prepare(`INSERT INTO payroll_run(id,business_id,period_start,period_end,timezone,settlement_start,settlement_end,created_at,finalized_at)
      VALUES ('legacy-payroll-run','cafe','2026-08-01','2026-09-01','UTC','2026-08-01T00:00:00Z','2026-09-01T00:00:00Z','2026-09-02T00:00:00Z','2026-09-03T00:00:00Z')`),
    prepare(`INSERT INTO payroll_payslip(id,business_id,run_id,employee_id,employee_name,employee_code,branch_id,branch_name,currency,needs_base,gross_minor,deduction_minor,net_minor)
      SELECT 'legacy-payroll-slip',business_id,'legacy-payroll-run',id,employee_name,employee_code,primary_branch_id,'Main','USD',1,2100,0,2100
      FROM employee WHERE id='legacy-payroll-employee'`),
    prepare(`INSERT INTO payroll_payslip_line(id,business_id,payslip_id,component_code,label,direction,amount_minor,source,source_key,updated_at)
      VALUES ('legacy-payroll-base','cafe','legacy-payroll-slip','BASIC_SALARY','Basic salary','earning',1000,'salary','base','2026-09-02T00:00:00Z')`),
    prepare(`INSERT INTO payroll_payment(business_id,payslip_id,branch_id,amount_minor,paid_on,method,reference,recorded_at)
      SELECT business_id,id,branch_id,net_minor,'2026-09-04','cash','PAY-REF','2026-09-04T00:00:00Z'
      FROM payroll_payslip WHERE id='legacy-payroll-slip'`),
    ...[600, 500].map((amount, index) =>
      prepare(
        `INSERT INTO payroll_payslip_line(
      id,business_id,payslip_id,component_code,label,direction,amount_minor,reason,source,source_key,sale_line_id,sale_id,
      earning_branch_id,earning_branch_name,original_minor,original_currency,exchange_rate,claimed_at,updated_at)
      SELECT ?,'cafe','legacy-payroll-slip','STANDARD_COMMISSION','Standard commission','earning',?,'Checked sale','pos',?,?,'legacy-sale',
        branch_id,'Main',?,'KHR','0.00025','2026-09-03T00:00:00Z','2026-09-02T00:00:00Z'
      FROM payroll_payslip WHERE id='legacy-payroll-slip'`,
        `legacy-pos-${index}`,
        amount,
        `legacy-pos-key-${index}`,
        `legacy-sale-line-${index}`,
        amount * 40,
      ),
    ),
  ]);
}

export async function verifyLegacyPayroll(db, prepare, assert) {
  assert.deepEqual(
    await prepare(`SELECT r.branch_id AS run_branch, r.finalized_at, p.amount_minor, p.reference
    FROM payroll_run r JOIN payroll_payslip slip ON slip.run_id=r.id
    JOIN payroll_payment p ON p.business_id=slip.business_id AND p.payslip_id=slip.id AND p.branch_id=slip.branch_id
    WHERE r.id='legacy-payroll-run'`).first(),
    {
      run_branch: null,
      finalized_at: "2026-09-03T00:00:00Z",
      amount_minor: 2100,
      reference: "PAY-REF",
    },
  );
  const totals =
    await prepare(`SELECT component_code,amount_minor FROM payroll_payslip_line
    WHERE payslip_id='legacy-payroll-slip' AND source='commission_total' ORDER BY component_code`).all();
  assert.deepEqual(totals.results, [
    { component_code: "OT_COMMISSION", amount_minor: 0 },
    { component_code: "STANDARD_COMMISSION", amount_minor: 1100 },
  ]);
  const sales =
    await prepare(`SELECT ref.value->>'id' AS id,ref.value->>'amountMinor' AS amount_minor,
    ref.value->>'sourceKey' AS source_key,ref.value->>'reason' AS reason,ref.value->>'exchangeRate' AS exchange_rate
    FROM payroll_payslip_line total JOIN json_each(total.commission_refs_json) ref
    WHERE total.payslip_id='legacy-payroll-slip' ORDER BY id`).all();
  assert.deepEqual(
    sales.results,
    [600, 500].map((amount, index) => ({
      id: `legacy-pos-${index}`,
      amount_minor: amount,
      reason: "Checked sale",
      exchange_rate: "0.00025",
      source_key: `legacy-pos-key-${index}`,
    })),
  );
  assert.equal(
    await prepare(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='payroll_commission_detail'",
    ).first(),
    null,
  );
  assert.equal(
    await prepare(
      "SELECT net_minor FROM payroll_payslip WHERE id='legacy-payroll-slip'",
    ).first("net_minor"),
    2100,
  );
  assert.equal(
    await prepare(
      "SELECT amount_minor FROM payroll_payslip_line WHERE id='legacy-payroll-base'",
    ).first("amount_minor"),
    1000,
  );
  await db.batch([
    prepare("DELETE FROM payroll_run WHERE id='legacy-payroll-run'"),
    prepare("DELETE FROM employee WHERE id='legacy-payroll-employee'"),
  ]);
}

export function employeePayrollCases({
  test,
  assert,
  prepare,
  request,
  status,
  fixture,
  account,
  adminLogin,
}) {
  test("Employee overview estimates branch payroll before and after generation", async () => {
    const f = await fixture("payroll-overview");
    const profile = await f.profile("Overview register");
    const employees = "/api/admin/employees";
    const payroll = `${employees}/payroll`;
    const send = async (
      path,
      method = "GET",
      body,
      expected = 200,
      token = f.token,
    ) => status(await request(path, token, method, body), expected);
    const overview = `${payroll}/overview?branchId=${f.branch}`;
    const empty = await send(overview);
    const month = empty.periodStart.slice(0, 7);
    assert.equal(empty.currencies[0].trend.length, 6);
    assert.equal(empty.currencies[0].trend[0].netMinor, null);

    const employee = await send(
      employees,
      "POST",
      {
        employeeCode: "OVERVIEW-1",
        employeeName: "Estimate employee",
        branchIds: [f.branch],
        basicSalary: 250,
        basicSalaryCurrency: "USD",
      },
      201,
    );
    const main = await prepare(
      "SELECT id FROM branches WHERE business_id=? AND is_default=1",
      f.business,
    ).first("id");
    const other = await send(
      employees,
      "POST",
      {
        employeeCode: "OVERVIEW-2",
        employeeName: "Other branch employee",
        branchIds: [main],
        basicSalary: 250,
        basicSalaryCurrency: "USD",
      },
      201,
    );
    await prepare(
      "UPDATE employee SET basic_salary=100000,basic_salary_currency='KHR' WHERE business_id=? AND id=?",
      f.business,
      other.id,
    ).run();
    await send(
      `${employees}/salary-advances`,
      "POST",
      {
        employeeId: employee.id,
        paymentTypeId: f.settings.default_payment_type_id,
        advancedOn: empty.periodStart,
        amountMinor: 1000,
      },
      201,
    );

    const settledAt = `${empty.periodStart}T01:00:00.000Z`;
    await prepare(
      `INSERT INTO sales(id,business_id,branch_id,profile_id,status,business_date,currency,secondary_exchange_rate,
      tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,
      created_at,updated_at,settled_at,created_by,updated_by,settled_by)
      VALUES ('overview-sale',?,?,?,'paid',?,'KHR','0.00025','disabled',0,1,0,1,'walk-in','Guest','{}',?,?,?,?,?,?)`,
      f.business,
      f.branch,
      profile.id,
      empty.periodStart,
      settledAt,
      settledAt,
      settledAt,
      f.owner,
      f.owner,
      f.owner,
    ).run();
    await prepare(
      `INSERT INTO sale_products(id,sale_id,line_number,product_id,product_name,price_list_id,modifiers_json,
      quantity,unit_price_minor,subtotal_minor,tax_minor,total_minor,status)
      VALUES ('overview-line','overview-sale',1,?,'Service','normal','[]',1,1,1,0,1,'paid')`,
      f.product,
    ).run();
    for (const [type, amount] of [
      ["standard_rate", 40000],
      ["ot_rate", 8000],
    ]) {
      await prepare(
        `INSERT INTO sale_product_commission(business_id,branch_id,sale_product_id,employee_id,rate_type,rate_minor)
        VALUES (?,?,'overview-line',?,?,?)`,
        f.business,
        f.branch,
        employee.id,
        type,
        amount,
      ).run();
    }

    const priorMonth = empty.currencies[0].trend.at(-2).month.slice(0, 7);
    const prior = await send(payroll, "POST", {
      month: priorMonth,
      branchId: f.branch,
    });
    let revision = prior.run.revision;
    for (const action of ["submit", "approve", "finalize"]) {
      revision = (
        await send(`${payroll}/${prior.run.id}/${action}`, "POST", { revision })
      ).run.revision;
    }
    const before = (await send(overview)).currencies;
    assert.equal(before.length, 1);
    const [{ trend, ...estimate }] = before;
    assert.deepEqual(estimate, {
      currency: "USD",
      basicMinor: 25000,
      standardMinor: 1000,
      otMinor: 200,
      advanceMinor: 1000,
    });
    assert.equal(trend.at(-2).netMinor, 25000);
    assert.equal(trend.at(-1).netMinor, 25200);
    assert.equal(
      (await send(`${payroll}/overview`)).currencies.find(
        ({ currency }) => currency === "KHR",
      ).basicMinor,
      100000,
    );

    await send(payroll, "POST", { month, branchId: f.branch });
    assert.deepEqual((await send(overview)).currencies, before);

    const manager = "payroll-overview-manager";
    await account(manager, f.business, "manager");
    await send(overview, "GET", undefined, 403, await adminLogin(manager));
  });

  test("Employee payroll snapshots shared-branch pay, POS currency, refunds, and recorded payments", async (t) => {
    const f = await fixture("payroll-workflow");
    const profile = await f.profile("Payroll commission register");
    const base = "/api/admin/employees";
    const payroll = `${base}/payroll`;
    const send = async (
      path,
      method = "GET",
      body,
      expected = 200,
      token = f.token,
    ) => status(await request(path, token, method, body), expected);
    const main = await prepare(
      "SELECT id FROM branches WHERE business_id=? AND is_default=1",
      f.business,
    ).first("id");
    async function generateLegacyRun(month, nextMonth) {
      const id = `legacy-run-${month}`;
      const start = `2026-${month}-01`;
      const end = `2026-${nextMonth}-01`;
      const settlement = (day) =>
        new Date(Date.parse(day) - 7 * 3600_000).toISOString();
      await prepare(
        `INSERT INTO payroll_run(id,business_id,period_start,period_end,timezone,settlement_start,settlement_end,created_at,created_by)
        VALUES (?,?,?,?,'Asia/Phnom_Penh',?,?,?,?)`,
        id,
        f.business,
        start,
        end,
        settlement(start),
        settlement(end),
        start,
        f.owner,
      ).run();
      return send(`${payroll}/${id}/refresh`, "POST", { revision: 0 });
    }
    const shared = await send(
      base,
      "POST",
      {
        employeeCode: "PAY-1",
        employeeName: "Shared employee",
        branchIds: [main, f.branch],
        primaryBranchId: main,
        basicSalary: 500,
        basicSalaryCurrency: "USD",
      },
      201,
    );
    const single = await send(
      base,
      "POST",
      {
        employeeCode: "PAY-2",
        employeeName: "Single branch",
        branchIds: [main],
      },
      201,
    );

    const manager = "payroll-workflow-manager";
    await account(manager, f.business, "manager");
    const managerToken = await adminLogin(manager);
    assert.equal(
      (
        await send("/api/admin/workspace-access")
      ).accessibleControlPages.includes("employeePayroll"),
      true,
    );
    assert.equal(
      (
        await send(
          "/api/admin/workspace-access",
          "GET",
          undefined,
          200,
          managerToken,
        )
      ).accessibleControlPages.includes("employeePayroll"),
      false,
    );
    await send(payroll, "GET", undefined, 403, managerToken);
    const settingsPath = `${base}/settings/salary-components`;
    await send(settingsPath, "GET", undefined, 403, managerToken);
    const settings = await send(settingsPath);
    const expectedOrder = settings.components.map(({ code }) => code);
    assert.equal(expectedOrder.length, 7);
    assert.equal(
      settings.components.find(({ code }) => code === "SALARY_DEDUCTION")
        .visible,
      false,
    );
    assert.equal(expectedOrder[0], "BASIC_SALARY");
    const order = [...expectedOrder.slice(1), expectedOrder[0]];
    const reordered = await send(settingsPath, "PUT", { expectedOrder, order });
    assert.deepEqual(
      reordered.components.map(({ code }) => code),
      order,
    );
    assert.deepEqual(
      reordered.components.map(({ position }) => position),
      [1, 2, 3, 4, 5, 6, 7],
    );
    await send(settingsPath, "PUT", { expectedOrder, order }, 409);
    await send(
      settingsPath,
      "PUT",
      { expectedOrder: order, order: order.map(() => order[0]) },
      400,
    );

    async function sale(
      id,
      date,
      currency,
      rate,
      {
        reversal = null,
        saleStatus = "paid",
        branchId = f.branch,
        profileId = profile.id,
      } = {},
    ) {
      await prepare(
        `INSERT INTO sales(id,business_id,branch_id,profile_id,status,business_date,currency,secondary_exchange_rate,
        tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,
        created_at,updated_at,settled_at,created_by,updated_by,settled_by,reverses_sale_id)
        VALUES (?,?,?,?,?,?,?,?,'disabled',0,1,0,1,'walk-in','Guest','{}',?,?,?,?,?,?,?)`,
        id,
        f.business,
        branchId,
        profileId,
        saleStatus,
        date.slice(0, 10),
        currency,
        rate,
        date,
        date,
        saleStatus === "paid" ? date : null,
        f.owner,
        f.owner,
        f.owner,
        reversal,
      ).run();
    }
    async function earn(id, date, currency, rate, kind, minor, options) {
      await sale(id, date, currency, rate, options);
      await prepare(
        `INSERT INTO sale_products(id,sale_id,line_number,product_id,product_name,price_list_id,modifiers_json,
        quantity,unit_price_minor,subtotal_minor,tax_minor,total_minor,status) VALUES (?,?,1,?,?,'normal','[]',2,1,1,0,1,?)`,
        id + "-line",
        id,
        f.product,
        options?.serviceName ?? "Service",
        options?.saleStatus === "open" ? "new" : "paid",
      ).run();
      await prepare(
        `INSERT INTO sale_product_commission(business_id,branch_id,sale_product_id,employee_id,rate_type,rate_minor)
        VALUES (?,?,?,?,?,?)`,
        f.business,
        options?.branchId ?? f.branch,
        id + "-line",
        options?.employeeId ?? shared.id,
        kind,
        minor,
      ).run();
    }

    // Midnight on 01/05/2026 in the business timezone, despite the sale's earlier business date.
    await earn(
      "payroll-standard",
      "2026-04-30T17:00:00.000Z",
      "KHR",
      "0.00025",
      "standard_rate",
      40000,
      { serviceName: "Traditional massage" },
    );
    await prepare(
      "UPDATE sales SET document_number=? WHERE business_id=? AND id=?",
      "PAYROLL-INV-001",
      f.business,
      "payroll-standard",
    ).run();
    await earn(
      "payroll-ot",
      "2026-05-01T01:00:00.000Z",
      "USD",
      "4000",
      "ot_rate",
      450,
    );
    await earn(
      "payroll-to-refund",
      "2026-05-02T03:00:00.000Z",
      "USD",
      "4000",
      "standard_rate",
      2500,
    );
    await earn(
      "payroll-too-early",
      "2026-04-30T16:59:59.999Z",
      "USD",
      "4000",
      "standard_rate",
      800,
    );
    await earn(
      "payroll-unpaid",
      "2026-05-03T00:00:00.000Z",
      "USD",
      "4000",
      "standard_rate",
      900,
      { saleStatus: "open" },
    );
    await prepare(
      "UPDATE employee SET photo_id=? WHERE business_id=? AND id=?",
      "payroll-test-photo",
      f.business,
      shared.id,
    ).run();
    let may = await generateLegacyRun("05", "06");
    assert.equal(may.payslips.length, 2);
    assert.deepEqual(
      may.components.map(({ code }) => code),
      order,
    );
    const sharedSlip = may.payslips.find(
      (item) => item.employeeId === shared.id,
    );
    const singleSlip = may.payslips.find(
      (item) => item.employeeId === single.id,
    );
    assert.equal(sharedSlip.hasPhoto, true);
    const runPath = `${payroll}/${may.run.id}`;
    const sharedPath = `${runPath}/payslips/${sharedSlip.id}`;
    const singlePath = `${runPath}/payslips/${singleSlip.id}`;
    const initial = await send(sharedPath);
    assert.equal(initial.lines[0].code, "STANDARD_COMMISSION");
    assert.deepEqual(
      initial.lines
        .filter(({ source }) => source === "commission_total")
        .map(({ code, amountMinor }) => [code, amountMinor]),
      [
        ["STANDARD_COMMISSION", 3500],
        ["OT_COMMISSION", 450],
      ],
    );
    assert.equal(initial.payslip.componentAmounts.STANDARD_COMMISSION, 3500);
    assert.equal(initial.payslip.branchId, main);
    assert.equal(initial.branches.length, 2);
    assert.equal((await send(singlePath)).branches.length, 1);
    assert.equal(singleSlip.branchId, main);
    assert.equal(singleSlip.missingBase, 1);
    assert.equal(singleSlip.hasPhoto, false);
    assert.equal(
      initial.commissionDetails.find(
        (line) => line.saleId === "payroll-standard",
      ).amountMinor,
      1000,
    );
    assert.equal(
      initial.commissionDetails.find((line) => line.saleId === "payroll-ot")
        .amountMinor,
      450,
    );
    assert.equal(initial.commissionDetails.length, 3);
    await send(
      `${runPath}/finalize`,
      "POST",
      { revision: may.run.revision },
      409,
    );
    may = await send(`${runPath}/submit`, "POST", {
      revision: may.run.revision,
    });
    assert.ok(may.run.submittedAt);
    assert.equal(
      may.payslips.find(({ id }) => id === singleSlip.id).missingBase,
      1,
    );
    may = await send(`${runPath}/approve`, "POST", {
      revision: may.run.revision,
    });
    assert.ok(may.run.approvedAt);
    await send(
      `${runPath}/revoke-approval`,
      "POST",
      { revision: may.run.revision },
      400,
    );
    await send(
      `${runPath}/refresh`,
      "POST",
      { revision: may.run.revision },
      409,
    );
    may = await send(`${runPath}/revoke-approval`, "POST", {
      revision: may.run.revision,
      note: "Review overtime entries",
    });
    assert.equal(may.run.status, "changesRequested");
    assert.equal(may.run.reviewNote, "Review overtime entries");
    assert.equal(may.run.approvedAt, null);
    const otherBusiness = await fixture("payroll-foreign");
    await send(runPath, "GET", undefined, 404, otherBusiness.token);

    const gridPath = `${runPath}/components`;
    const gridEdit = {
      revision: may.run.revision,
      payslips: [
        {
          payslipId: singleSlip.id,
          amounts: [{ code: "OVERTIME_PAY", amountMinor: 0 }],
        },
        {
          payslipId: sharedSlip.id,
          amounts: [{ code: "OVERTIME_PAY", amountMinor: 100 }],
        },
      ],
    };
    await send(
      gridPath,
      "PATCH",
      {
        ...gridEdit,
        payslips: [
          {
            payslipId: singleSlip.id,
            amounts: [{ code: "BASIC_SALARY", amountMinor: 0 }],
          },
        ],
      },
      400,
    );
    await send(
      gridPath,
      "PATCH",
      {
        ...gridEdit,
        payslips: [
          gridEdit.payslips[0],
          {
            payslipId: sharedSlip.id,
            amounts: [{ code: "OT_COMMISSION", amountMinor: 1000 }],
          },
        ],
      },
      400,
    );
    assert.equal((await send(singlePath)).payslip.missingBase, 1);
    const gridSaved = await send(gridPath, "PATCH", gridEdit);
    assert.equal(gridSaved.run.revision, may.run.revision + 1);
    assert.equal(
      gridSaved.payslips.find(({ id }) => id === sharedSlip.id).componentAmounts
        .OVERTIME_PAY,
      100,
    );
    const gridEvent = (await send(`${runPath}/history`)).history.at(-1);
    assert.equal(gridEvent.action, "edit");
    assert.equal(gridEvent.actorId, f.owner);
    const overtimeChange = gridEvent.changes.find(
      ({ employeeId, code }) =>
        employeeId === shared.id && code === "OVERTIME_PAY",
    );
    assert.equal(overtimeChange.beforeMinor, null);
    assert.equal(overtimeChange.afterMinor, 100);
    assert.equal(overtimeChange.currency, "USD");
    await send(gridPath, "PATCH", gridEdit, 409);
    await send(
      singlePath,
      "PATCH",
      {
        revision: gridSaved.run.revision,
        action: "salary",
        amountMinor: 0,
        reason: "Manual override",
      },
      400,
    );
    const withoutSalary = await send(singlePath, "PATCH", {
      revision: gridSaved.run.revision,
      action: "recalculate-basic-salary",
    });
    assert.equal(withoutSalary.run.revision, gridSaved.run.revision);
    assert.equal(withoutSalary.payslip.missingBase, 1);
    assert.equal(
      (await send(`${runPath}/history`)).history.at(-1).revision,
      gridEvent.revision,
    );
    const added = await send(sharedPath, "PATCH", {
      revision: gridSaved.run.revision,
      action: "add",
      code: "BONUS",
      amountMinor: 500,
      reason: "Performance",
    });
    await send(
      sharedPath,
      "PATCH",
      {
        revision: may.run.revision,
        action: "add",
        code: "BONUS",
        amountMinor: 500,
        reason: "Stale request",
      },
      409,
    );
    const adjusted = await send(sharedPath, "PATCH", {
      revision: added.run.revision,
      action: "add",
      code: "DEDUCTION",
      amountMinor: 100,
      reason: "Prior adjustment",
    });
    const picked = await send(sharedPath, "PATCH", {
      revision: adjusted.run.revision,
      action: "branch",
      branchId: f.branch,
    });
    assert.equal(picked.payslip.branchId, f.branch);
    const inlineBonus = await send(sharedPath, "PATCH", {
      action: "components",
      revision: picked.run.revision,
      amounts: [
        { code: "BONUS", amountMinor: 650 },
        { code: "OVERTIME_PAY", amountMinor: 200 },
      ],
    });
    assert.equal(inlineBonus.payslip.componentAmounts.BONUS, 650);
    assert.equal(inlineBonus.payslip.componentAmounts.OVERTIME_PAY, 200);
    const bonusLine = inlineBonus.lines.find(
      (line) => line.code === "BONUS" && line.amountMinor === 150,
    );
    assert.equal(bonusLine.reason, null);
    const noted = await send(sharedPath, "PATCH", {
      action: "reason",
      revision: inlineBonus.run.revision,
      lineId: bonusLine.id,
      reason: "Bonus review",
    });
    assert.equal(noted.payslip.componentAmounts.BONUS, 650);
    assert.equal(
      noted.lines.find((line) => line.id === bonusLine.id).reason,
      "Bonus review",
    );
    await send(
      sharedPath,
      "PATCH",
      {
        action: "components",
        revision: noted.run.revision,
        amounts: [
          { code: "BONUS", amountMinor: 700 },
          { code: "NOT_A_COMPONENT", amountMinor: 100 },
        ],
      },
      400,
    );
    assert.equal((await send(sharedPath)).payslip.componentAmounts.BONUS, 650);
    const restoredBonus = await send(sharedPath, "PATCH", {
      action: "components",
      revision: noted.run.revision,
      amounts: [
        { code: "BONUS", amountMinor: 500 },
        { code: "OVERTIME_PAY", amountMinor: 0 },
      ],
    });
    const savedBonus = restoredBonus.lines.find(
      (line) => line.id === bonusLine.id,
    );
    assert.equal(savedBonus.reason, "Bonus review");
    assert.equal(savedBonus.amountMinor, 0);
    const cleared = await send(sharedPath, "PATCH", {
      action: "reason",
      revision: restoredBonus.run.revision,
      lineId: bonusLine.id,
      reason: "",
    });
    assert.equal(
      cleared.lines.find((line) => line.id === bonusLine.id).reason,
      null,
    );
    const posLine = cleared.commissionDetails.find(
      (line) => line.saleId === "payroll-standard",
    );
    const otDetail = cleared.commissionDetails.find(
      ({ code }) => code === "OT_COMMISSION",
    );
    assert.equal(posLine.saleId, "payroll-standard");
    assert.equal(posLine.saleLineId, "payroll-standard-line");
    assert.equal(posLine.saleDocumentNumber, "PAYROLL-INV-001");
    assert.equal(posLine.serviceName, "Traditional massage");
    assert.equal(otDetail.saleDocumentNumber, null);
    assert.equal(otDetail.serviceName, "Service");
    for (const detail of [posLine, otDetail]) {
      await send(
        sharedPath,
        "PATCH",
        {
          action: "reason",
          revision: cleared.run.revision,
          lineId: detail.id,
          reason: "Commission checked",
        },
        404,
      );
    }
    await send(
      sharedPath,
      "PATCH",
      {
        revision: cleared.run.revision,
        action: "component",
        code: "STANDARD_COMMISSION",
        amountMinor: 2000,
      },
      400,
    );
    await send(
      sharedPath,
      "PATCH",
      {
        revision: cleared.run.revision,
        action: "components",
        amounts: [
          { code: "BONUS", amountMinor: 600 },
          { code: "OT_COMMISSION", amountMinor: 2000 },
        ],
      },
      400,
    );
    await send(
      sharedPath,
      "PATCH",
      {
        revision: cleared.run.revision,
        action: "remove",
        lineId: posLine.id,
      },
      400,
    );
    const locked = await send(sharedPath);
    assert.equal(locked.run.revision, cleared.run.revision);
    assert.equal(locked.payslip.componentAmounts.STANDARD_COMMISSION, 3500);
    assert.equal(locked.payslip.componentAmounts.OT_COMMISSION, 450);
    assert.equal(locked.payslip.componentAmounts.BONUS, 500);
    await send(
      `${runPath}/approve`,
      "POST",
      { revision: locked.run.revision },
      409,
    );
    await send(
      `${runPath}/submit`,
      "POST",
      { revision: locked.run.revision },
      403,
      managerToken,
    );
    await send(
      `${runPath}/approval-recipients`,
      "GET",
      undefined,
      403,
      managerToken,
    );
    const recipients = await send(`${runPath}/approval-recipients`);
    const ownerEmail = await prepare(
      "SELECT email FROM users WHERE id=?",
      f.owner,
    ).first("email");
    assert.deepEqual(
      recipients.owners.map(({ email }) => email),
      [ownerEmail],
    );
    const firstSubmission = await send(`${runPath}/submit`, "POST", {
      revision: locked.run.revision,
    });
    assert.ok(firstSubmission.run.submittedAt);
    assert.equal(firstSubmission.run.approvedAt, null);
    assert.equal(
      await prepare(
        "SELECT submitted_by FROM payroll_run WHERE id=?",
        may.run.id,
      ).first("submitted_by"),
      f.owner,
    );
    const repeatSubmission = await send(`${runPath}/submit`, "POST", {
      revision: firstSubmission.run.revision,
    });
    assert.equal(repeatSubmission.run.revision, firstSubmission.run.revision);
    await send(
      `${runPath}/approve`,
      "POST",
      { revision: firstSubmission.run.revision },
      403,
      managerToken,
    );
    const firstApproval = await send(`${runPath}/approve`, "POST", {
      revision: firstSubmission.run.revision,
    });
    assert.ok(firstApproval.run.approvedAt);
    assert.equal(
      firstApproval.run.submittedAt,
      firstSubmission.run.submittedAt,
    );
    const reasonEdit = {
      action: "reasons",
      revision: firstApproval.run.revision,
      reasons: [
        {
          lineId: cleared.lines.find(({ code }) => code === "BASIC_SALARY").id,
          reason: "Base pay checked",
        },
      ],
    };
    await send(sharedPath, "PATCH", reasonEdit, 409);
    const returned = await send(`${runPath}/revoke-approval`, "POST", {
      revision: firstApproval.run.revision,
      note: "Check the base pay reason",
    });
    const editedAfterApproval = await send(sharedPath, "PATCH", {
      ...reasonEdit,
      revision: returned.run.revision,
    });
    assert.equal(editedAfterApproval.run.approvedAt, null);
    assert.equal(editedAfterApproval.run.submittedAt, null);
    await send(
      `${runPath}/finalize`,
      "POST",
      { revision: editedAfterApproval.run.revision },
      409,
    );
    await send(
      `${runPath}/approve`,
      "POST",
      { revision: editedAfterApproval.run.revision },
      409,
    );
    const resubmitted = await send(`${runPath}/submit`, "POST", {
      revision: editedAfterApproval.run.revision,
    });
    const approvedBeforeRefund = await send(`${runPath}/approve`, "POST", {
      revision: resubmitted.run.revision,
    });
    await sale(
      "payroll-refund-in-may",
      "2026-05-21T00:00:00.000Z",
      "USD",
      "4000",
      { reversal: "payroll-to-refund" },
    );
    await send(
      `${runPath}/finalize`,
      "POST",
      { revision: approvedBeforeRefund.run.revision },
      409,
    );
    const reopenAfterRefund = await send(`${runPath}/revoke-approval`, "POST", {
      revision: approvedBeforeRefund.run.revision,
      note: "A POS refund changed the commission",
    });
    may = await send(`${runPath}/refresh`, "POST", {
      revision: reopenAfterRefund.run.revision,
    });
    assert.equal(may.run.approvedAt, null);
    assert.equal(may.run.submittedAt, null);
    await send(payroll, "POST", { month: "2026-05", branchId: main }, 409);
    const repeated = await send(runPath);
    assert.equal(repeated.run.id, may.run.id);
    assert.equal(repeated.run.revision, may.run.revision);
    const refreshed = await send(sharedPath);
    assert.equal(
      refreshed.commissionDetails.find((line) => line.id === posLine.id).reason,
      null,
    );
    assert.equal(
      refreshed.commissionDetails.some(
        (line) => line.saleId === "payroll-to-refund",
      ),
      false,
    );
    assert.equal(refreshed.payslip.componentAmounts.STANDARD_COMMISSION, 1000);
    assert.equal(refreshed.payslip.componentAmounts.OT_COMMISSION, 450);
    assert.equal(refreshed.payslip.netMinor, 51850);
    assert.equal(
      refreshed.lines.filter(
        (line) => line.source === "manual" && line.amountMinor > 0,
      ).length,
      2,
    );
    const submission = await send(`${runPath}/submit`, "POST", {
      revision: may.run.revision,
    });
    const approval = await send(`${runPath}/approve`, "POST", {
      revision: submission.run.revision,
    });
    const finalized = await send(`${runPath}/finalize`, "POST", {
      revision: approval.run.revision,
    });
    assert.equal(finalized.run.approvedAt, approval.run.approvedAt);
    assert.equal(finalized.run.submittedAt, submission.run.submittedAt);
    assert.ok(finalized.run.finalizedAt);
    assert.equal(
      await prepare(
        `SELECT count(*) AS count FROM payroll_payslip_line total JOIN json_each(total.commission_refs_json) ref
      JOIN payroll_payslip p ON p.business_id=total.business_id AND p.id=total.payslip_id
      JOIN payroll_run r ON r.business_id=p.business_id AND r.id=p.run_id
      WHERE total.payslip_id=? AND r.finalized_at IS NOT NULL AND ref.value->>'sourceKey' IS NOT NULL`,
        sharedSlip.id,
      ).first("count"),
      2,
    );
    assert.equal(
      (
        await send(`${runPath}/finalize`, "POST", {
          revision: may.run.revision,
        })
      ).run.finalizedAt,
      finalized.run.finalizedAt,
    );
    await send(
      sharedPath,
      "PATCH",
      {
        revision: finalized.run.revision,
        action: "recalculate-basic-salary",
      },
      409,
    );
    const input = {
      paidOn: "2026-06-01",
      method: "bank_transfer",
      reference: "TRANSFER-1",
    };
    assert.equal(
      (await send(`${sharedPath}/payment`, "POST", input)).payment.amountMinor,
      51850,
    );
    assert.equal(
      (await send(`${sharedPath}/payment`, "POST", input)).payment.reference,
      "TRANSFER-1",
    );
    await send(
      `${sharedPath}/payment`,
      "POST",
      { ...input, reference: "TRANSFER-2" },
      409,
    );
    await send(`${singlePath}/payment`, "POST", input, 400);
    const acknowledgments = await send(
      `${runPath}/print-data?type=acknowledgment&revision=${finalized.run.revision}`,
    );
    assert.equal(acknowledgments.run.status, "finalized");
    assert.deepEqual(
      acknowledgments.payslips.map(({ id }) => id),
      [sharedSlip.id],
    );
    assert.equal(acknowledgments.payslips[0].payment.reference, "TRANSFER-1");
    assert.equal(
      await prepare(
        "SELECT branch_id FROM payroll_payment WHERE payslip_id=?",
        sharedSlip.id,
      ).first("branch_id"),
      f.branch,
    );

    await prepare(
      "UPDATE sale_product_commission SET rate_minor=? WHERE business_id=? AND sale_product_id=?",
      80000,
      f.business,
      posLine.saleLineId,
    ).run();
    const afterPosEdit = await send(sharedPath);
    assert.equal(
      afterPosEdit.payslip.componentAmounts.STANDARD_COMMISSION,
      1000,
    );
    assert.equal(
      afterPosEdit.commissionDetails.find(({ id }) => id === posLine.id)
        .amountMinor,
      2000,
    );
    assert.deepEqual(afterPosEdit.changedCommissionCodes, [
      "STANDARD_COMMISSION",
    ]);
    const otLine = afterPosEdit.commissionDetails.find(
      ({ code }) => code === "OT_COMMISSION",
    );
    await prepare(
      "DELETE FROM sale_product_commission WHERE business_id=? AND sale_product_id=?",
      f.business,
      otLine.saleLineId,
    ).run();
    const afterPosDelete = await send(sharedPath);
    assert.equal(afterPosDelete.payslip.componentAmounts.OT_COMMISSION, 450);
    assert.equal(
      afterPosDelete.commissionDetails.some(({ id }) => id === otLine.id),
      false,
    );
    assert.ok(afterPosDelete.changedCommissionCodes.includes("OT_COMMISSION"));

    await sale(
      "payroll-refund-after-finalization",
      "2026-06-05T00:00:00.000Z",
      "KHR",
      "0.00025",
      { reversal: "payroll-standard" },
    );
    await earn(
      "payroll-commission-only",
      "2026-06-06T00:00:00.000Z",
      "USD",
      "4000",
      "standard_rate",
      850,
      { employeeId: single.id },
    );
    const june = await generateLegacyRun("06", "07");
    const juneShared = june.payslips.find(
      (item) => item.employeeId === shared.id,
    );
    const junePath = `${payroll}/${june.run.id}/payslips/${juneShared.id}`;
    const refund = await send(junePath);
    assert.equal(refund.refunds[0].amountMinor, 1000);
    assert.equal(refund.commissionDetails.length, 0);
    const reviewed = await send(junePath, "PATCH", {
      revision: june.run.revision,
      action: "refund",
      reviewId: refund.refunds[0].id,
      deduct: true,
      reason: "Approved refund adjustment",
    });
    assert.equal(reviewed.refunds.length, 0);
    assert.equal(reviewed.payslip.netMinor, 49000);
    assert.equal((await send(sharedPath)).payslip.netMinor, 51850);
    await send(`${base}/${shared.id}`, "PATCH", {
      revision: shared.revision,
      branchIds: [f.branch],
      primaryBranchId: f.branch,
    });
    const refreshedJune = await send(
      `${payroll}/${june.run.id}/refresh`,
      "POST",
      {
        revision: reviewed.run.revision,
      },
    );
    const juneDetails = await send(junePath);
    assert.equal(juneDetails.payslip.netMinor, 49000);
    assert.equal(juneDetails.payslip.branchId, f.branch);
    assert.equal(juneDetails.branches.length, 1);
    const singleInJune = (result) =>
      result.payslips.find(({ employeeId }) => employeeId === single.id);
    assert.equal(singleInJune(refreshedJune).missingBase, 1);
    const recalculatedCommissionOnly = await send(
      `${payroll}/${june.run.id}/payslips/${singleInJune(refreshedJune).id}`,
      "PATCH",
      {
        revision: refreshedJune.run.revision,
        action: "recalculate-basic-salary",
      },
    );
    assert.equal(
      recalculatedCommissionOnly.run.revision,
      refreshedJune.run.revision,
    );
    assert.equal(
      recalculatedCommissionOnly.payslip.componentAmounts.BASIC_SALARY,
      undefined,
    );
    assert.equal(recalculatedCommissionOnly.payslip.netMinor, 850);
    const juneSubmission = await send(
      `${payroll}/${june.run.id}/submit`,
      "POST",
      {
        revision: refreshedJune.run.revision,
      },
    );
    const juneApproval = await send(
      `${payroll}/${june.run.id}/approve`,
      "POST",
      {
        revision: juneSubmission.run.revision,
      },
    );
    const finalizedJune = await send(
      `${payroll}/${june.run.id}/finalize`,
      "POST",
      { revision: juneApproval.run.revision },
    );
    assert.ok(finalizedJune.run.finalizedAt);
    const commissionOnly = singleInJune(finalizedJune);
    assert.equal(commissionOnly.componentAmounts.BASIC_SALARY, undefined);
    assert.equal(commissionOnly.componentAmounts.STANDARD_COMMISSION, 850);
    assert.equal(commissionOnly.netMinor, 850);
    const july = await generateLegacyRun("07", "08");
    const julyShared = july.payslips.find(
      (item) => item.employeeId === shared.id,
    );
    assert.equal(julyShared.refundReviews, 0);
    assert.equal(julyShared.netMinor, 50000);

    const earningCode = "CUSTOM_11111111111111111111111111111111";
    const deductionCode = "CUSTOM_22222222222222222222222222222222";
    const alwaysVisible = [
      "BASIC_SALARY",
      "STANDARD_COMMISSION",
      "OT_COMMISSION",
    ];
    const julyRun = `${payroll}/${july.run.id}`;
    await prepare(
      "UPDATE payroll_component SET is_visible=0 WHERE business_id=? AND code IN (?,?,?)",
      f.business,
      ...alwaysVisible,
    ).run();
    const before = await send(settingsPath);
    const legacyRun = await send(julyRun);
    for (const code of alwaysVisible) {
      assert.equal(
        before.components.find((component) => component.code === code).visible,
        true,
      );
      assert.equal(
        legacyRun.components.find((component) => component.code === code)
          .visible,
        true,
      );
      await send(
        settingsPath,
        "PUT",
        {
          revision: before.revision,
          components: before.components.map((component) =>
            component.code === code
              ? { ...component, visible: false }
              : component,
          ),
        },
        400,
      );
      await send(
        settingsPath,
        "PUT",
        {
          revision: before.revision,
          components: before.components.map((component) =>
            component.code === code
              ? { ...component, label: "Renamed protected component" }
              : component,
          ),
        },
        400,
      );
    }
    const definitions = [
      {
        code: earningCode,
        label: "Travel allowance",
        direction: "earning",
        visible: true,
      },
      ...before.components.map((component) => ({
        ...component,
        label:
          component.code === "BONUS" ? "Performance bonus" : component.label,
        visible: component.code !== "OVERTIME_PAY",
      })),
      {
        code: deductionCode,
        label: "Uniform charge",
        direction: "deduction",
        visible: true,
      },
    ];
    const updated = await send(settingsPath, "PUT", {
      revision: before.revision,
      components: definitions,
    });
    assert.equal(updated.components[0].code, earningCode);
    assert.equal(updated.components[0].directionEditable, true);
    const julyPath = `${julyRun}/payslips/${julyShared.id}`;
    const config = (await send(julyRun)).components;
    assert.equal(config[0].code, earningCode);
    assert.equal(
      config.find(({ code }) => code === "OVERTIME_PAY").visible,
      false,
    );
    assert.equal(
      config.find(({ code }) => code === "BONUS").label,
      "Performance bonus",
    );
    const historical = await send(sharedPath);
    assert.equal(historical.payslip.netMinor, 51850);
    assert.equal(historical.payslip.componentAmounts.OT_COMMISSION, 450);
    assert.equal(
      historical.lines.find(({ code }) => code === "BONUS").label,
      "Bonus",
    );
    await send(
      settingsPath,
      "PUT",
      { revision: before.revision, components: definitions },
      409,
    );

    const withAllowance = await send(julyPath, "PATCH", {
      revision: july.run.revision,
      action: "add",
      code: earningCode,
      amountMinor: 1200,
      reason: "Work travel",
    });
    const withCharge = await send(julyPath, "PATCH", {
      revision: withAllowance.run.revision,
      action: "components",
      amounts: [{ code: deductionCode, amountMinor: 300 }],
    });
    assert.equal(withCharge.payslip.grossMinor, 51200);
    assert.equal(withCharge.payslip.deductionMinor, 300);
    assert.equal(withCharge.payslip.netMinor, 50900);
    const current = await send(settingsPath);
    assert.equal(current.components[0].directionEditable, false);
    const changeDirection = (code) =>
      current.components.map((component) =>
        component.code === code
          ? { ...component, direction: "deduction" }
          : component,
      );
    for (const code of [earningCode, "OT_COMMISSION"])
      await send(
        settingsPath,
        "PUT",
        { revision: current.revision, components: changeDirection(code) },
        409,
      );
    await send(settingsPath, "PUT", {
      revision: current.revision,
      components: current.components.map((component) =>
        component.code === earningCode
          ? { ...component, label: "Transport allowance", visible: false }
          : component,
      ),
    });
    const renamed = await send(julyPath);
    assert.equal(renamed.lines[0].label, "Transport allowance");
    assert.equal(renamed.payslip.netMinor, 50900);

    const sharedBase = renamed.lines.find(
      ({ code }) => code === "BASIC_SALARY",
    );
    const notedSalary = await send(julyPath, "PATCH", {
      revision: renamed.run.revision,
      action: "reason",
      lineId: sharedBase.id,
      reason: "Reviewed by owner",
    });
    const saveEmployeeSalary = async (employeeId, basicSalary) => {
      const path = `${base}/${employeeId}/basic-salary`;
      const { revision, currency } = await send(path);
      return send(path, "PATCH", { revision, currency, basicSalary });
    };
    assert.equal((await saveEmployeeSalary(shared.id, 525)).amountMinor, 52500);
    assert.equal(
      (await send(julyPath)).payslip.componentAmounts.BASIC_SALARY,
      50000,
    );
    const syncedSlip = await send(julyPath, "PATCH", {
      revision: notedSalary.run.revision,
      action: "recalculate-basic-salary",
    });
    assert.equal(syncedSlip.payslip.componentAmounts.BASIC_SALARY, 52500);
    assert.equal(syncedSlip.payslip.netMinor, 53400);
    assert.equal(
      syncedSlip.lines.find(({ id }) => id === sharedBase.id).reason,
      "Reviewed by owner",
    );
    const otherJulySlip = (await send(julyRun)).payslips.find(
      ({ employeeId }) => employeeId === single.id,
    );
    assert.equal(otherJulySlip.missingBase, 1);
    assert.equal((await saveEmployeeSalary(single.id, 125)).amountMinor, 12500);
    const firstSalary = await send(
      `${julyRun}/payslips/${otherJulySlip.id}`,
      "PATCH",
      {
        revision: syncedSlip.run.revision,
        action: "recalculate-basic-salary",
      },
    );
    assert.equal(firstSalary.payslip.componentAmounts.BASIC_SALARY, 12500);
    assert.equal(firstSalary.payslip.netMinor, 12500);
    assert.equal(firstSalary.payslip.missingBase, 0);
    await send(
      julyPath,
      "PATCH",
      {
        revision: notedSalary.run.revision,
        action: "recalculate-basic-salary",
      },
      409,
    );
    const recalculate = `${julyRun}/recalculate-basic-salary`;
    await send(
      recalculate,
      "POST",
      { revision: firstSalary.run.revision },
      403,
      managerToken,
    );
    assert.equal((await saveEmployeeSalary(single.id, 0)).amountMinor, 0);
    const synced = await send(recalculate, "POST", {
      revision: firstSalary.run.revision,
    });
    const julySingle = synced.payslips.find(
      ({ employeeId }) => employeeId === single.id,
    );
    assert.equal(julySingle.componentAmounts.BASIC_SALARY, 0);
    assert.equal(julySingle.missingBase, 0);
    const recalculated = await send(julyPath);
    assert.equal(recalculated.payslip.netMinor, 53400);
    assert.equal(
      recalculated.lines.find(({ id }) => id === sharedBase.id).reason,
      "Reviewed by owner",
    );
    await send(recalculate, "POST", { revision: syncedSlip.run.revision }, 409);
    await prepare(
      "UPDATE employee SET basic_salary=?,basic_salary_currency='KHR' WHERE business_id=? AND id=?",
      250000,
      f.business,
      single.id,
    ).run();
    await send(
      `${julyRun}/payslips/${julySingle.id}`,
      "PATCH",
      {
        revision: synced.run.revision,
        action: "recalculate-basic-salary",
      },
      400,
    );
    const repeatSync = await send(recalculate, "POST", {
      revision: synced.run.revision,
    });
    assert.equal(
      repeatSync.payslips.find(({ id }) => id === julySingle.id)
        .componentAmounts.BASIC_SALARY,
      0,
    );
    assert.equal(
      repeatSync.payslips.find(({ id }) => id === julyShared.id).netMinor,
      53400,
    );
    await send(
      `${runPath}/recalculate-basic-salary`,
      "POST",
      { revision: finalized.run.revision },
      409,
    );
    assert.equal((await send(sharedPath)).payslip.netMinor, 51850);
    await t.test(
      "separate monthly runs use the primary branch for salary and the earning branch for commissions",
      async () => {
        const setPrimary = (branchId) =>
          prepare(
            "UPDATE employee SET primary_branch_id=? WHERE business_id=? AND id=?",
            branchId,
            f.business,
            shared.id,
          ).run();
        await prepare(
          "INSERT INTO employee_branches(business_id,employee_id,branch_id) VALUES (?,?,?)",
          f.business,
          shared.id,
          main,
        ).run();
        await setPrimary(main);
        const mainRegister = {
          branchId: main,
          profileId: "payroll-workflow-main-register",
        };
        await prepare(
          "INSERT INTO pos_profiles(id,business_id,branch_id,name,config_json) VALUES (?,?,?,'Main register','{}')",
          mainRegister.profileId,
          f.business,
          main,
        ).run();
        await earn(
          "payroll-main-september",
          "2026-09-03T00:00:00Z",
          "USD",
          "4000",
          "standard_rate",
          700,
          mainRegister,
        );
        await earn(
          "payroll-other-september",
          "2026-09-03T00:00:00Z",
          "USD",
          "4000",
          "ot_rate",
          350,
        );
        const branchList = await send(payroll);
        assert.deepEqual(
          new Set(branchList.branches.map(({ id }) => id)),
          new Set([main, f.branch]),
        );
        await send(payroll, "POST", { month: "2026-09" }, 400);
        await send(
          payroll,
          "POST",
          { month: "2026-09", branchId: "unknown-branch" },
          400,
        );
        const create = (branchId, month = "2026-09") =>
          send(payroll, "POST", { month, branchId });
        const primary = await create(main);
        const other = await create(f.branch);
        assert.notEqual(primary.run.id, other.run.id);
        assert.equal(primary.run.branchId, main);
        assert.equal(other.run.branchId, f.branch);
        assert.equal(other.run.branchName, "Sale types");
        assert.equal((await create(f.branch)).run.id, other.run.id);
        const sharedIn = ({ payslips }) =>
          payslips.find(({ employeeId }) => employeeId === shared.id);
        const primarySlip = sharedIn(primary);
        const otherSlip = sharedIn(other);
        assert.equal(primarySlip.branchId, main);
        assert.equal(otherSlip.branchId, f.branch);
        assert.deepEqual(primarySlip.componentAmounts, {
          BASIC_SALARY: 52500,
          STANDARD_COMMISSION: 700,
          OT_COMMISSION: 0,
        });
        assert.deepEqual(otherSlip.componentAmounts, {
          STANDARD_COMMISSION: 0,
          OT_COMMISSION: 350,
        });
        assert.equal(otherSlip.missingBase, 0);
        assert.deepEqual(
          other.payslips.map(({ employeeId }) => employeeId),
          [shared.id],
        );
        const pathFor = ({ run }, slip) =>
          `${payroll}/${run.id}/payslips/${slip.id}`;
        const otherPath = pathFor(other, otherSlip);
        assert.deepEqual((await send(otherPath)).branches, []);
        assert.deepEqual(
          (await send(otherPath)).commissionDetails.map(({ saleId }) => saleId),
          ["payroll-other-september"],
        );
        assert.deepEqual(
          (await send(pathFor(primary, primarySlip))).commissionDetails.map(
            ({ saleId }) => saleId,
          ),
          ["payroll-main-september"],
        );
        await send(
          otherPath,
          "PATCH",
          { revision: other.run.revision, action: "branch", branchId: main },
          400,
        );
        await send(
          otherPath,
          "PATCH",
          {
            revision: other.run.revision,
            action: "recalculate-basic-salary",
          },
          400,
        );
        const advance = ({ run }, action, expected = 200) =>
          send(
            `${payroll}/${run.id}/${action}`,
            "POST",
            { revision: run.revision },
            expected,
          );

        const approved = await advance(
          await advance(primary, "submit"),
          "approve",
        );
        await setPrimary(f.branch);
        await advance(approved, "finalize", 409);
        await setPrimary(main);
        await advance(approved, "finalize");
        await setPrimary(f.branch);
        const refreshed = await advance(other, "refresh");
        assert.equal(
          sharedIn(refreshed).componentAmounts.BASIC_SALARY,
          undefined,
        );
        await advance(
          await advance(await advance(refreshed, "submit"), "approve"),
          "finalize",
        );

        await sale(
          "payroll-main-october-refund",
          "2026-10-03T00:00:00Z",
          "USD",
          "4000",
          { ...mainRegister, reversal: "payroll-main-september" },
        );
        const nextPrimary = await create(main, "2026-10");
        const nextOther = await create(f.branch, "2026-10");
        assert.equal(sharedIn(nextPrimary).refundReviews, 1);
        assert.equal(sharedIn(nextPrimary).needsBase, 0);
        assert.equal(sharedIn(nextOther).refundReviews, 0);
        assert.equal(sharedIn(nextOther).componentAmounts.BASIC_SALARY, 52500);

        await prepare(
          "INSERT INTO employee_branches(business_id,employee_id,branch_id) VALUES (?,?,?)",
          f.business,
          single.id,
          f.branch,
        ).run();
        await prepare(
          "UPDATE employee SET primary_branch_id=? WHERE business_id=? AND id=?",
          f.branch,
          f.business,
          single.id,
        ).run();
        const previousBranch = await advance(nextPrimary, "refresh");
        const newPrimaryBranch = await advance(nextOther, "refresh");
        assert.equal(
          previousBranch.payslips.some(
            ({ employeeId }) => employeeId === single.id,
          ),
          false,
        );
        assert.equal(
          newPrimaryBranch.payslips.find(
            ({ employeeId }) => employeeId === single.id,
          ).componentAmounts.BASIC_SALARY,
          250000,
        );

        await prepare(
          "DELETE FROM sales WHERE business_id=? AND id='payroll-unpaid'",
          f.business,
        ).run();
        await prepare(
          "UPDATE branches SET is_active=0 WHERE business_id=? AND id=?",
          f.business,
          f.branch,
        ).run();
        await setPrimary(main);
        assert.deepEqual(
          (await send(payroll)).branches.map(({ id }) => id),
          [main],
        );
        const auto = await send(payroll, "POST", { month: "2026-11" });
        assert.equal(auto.run.branchId, main);
        assert.equal(sharedIn(auto).branchId, main);
        await send(
          payroll,
          "POST",
          { month: "2026-11", branchId: f.branch },
          400,
        );
      },
    );
    await t.test(
      "a branch preparer can submit and withdraw while the owner reviews",
      async () => {
        const preparer = "payroll-branch-preparer";
        const otherPreparer = "payroll-other-preparer";
        for (const user of [preparer, otherPreparer]) {
          await account(user, f.business, "manager");
          await prepare(
            "UPDATE users SET permissions=? WHERE id=?",
            JSON.stringify({ allow_prepare_payroll: true }),
            user,
          ).run();
          await prepare(
            "UPDATE memberships SET branch_access_restricted=1 WHERE business_id=? AND user_id=?",
            f.business,
            user,
          ).run();
          await prepare(
            "INSERT INTO user_branch_grants(business_id,user_id,branch_id) VALUES (?,?,?)",
            f.business,
            user,
            main,
          ).run();
        }
        const token = await adminLogin(preparer);
        const other = await adminLogin(otherPreparer);
        assert.equal(
          (
            await send(
              "/api/admin/workspace-access",
              "GET",
              undefined,
              200,
              token,
            )
          ).accessibleControlPages.includes("employeePayroll"),
          true,
        );
        const accessible = await send(payroll, "GET", undefined, 200, token);
        assert.deepEqual(
          accessible.branches.map(({ id }) => id),
          [main],
        );
        assert.ok(accessible.runs.every(({ branchId }) => branchId === main));
        await send(runPath, "GET", undefined, 404, token);
        await send(
          payroll,
          "POST",
          { month: "2027-03", branchId: f.branch },
          400,
          token,
        );

        const draft = await send(
          payroll,
          "POST",
          { month: "2027-03" },
          200,
          token,
        );
        assert.equal(draft.run.branchId, main);
        const path = `${payroll}/${draft.run.id}`;
        const decide = (result, action, note, expected = 200, actor = token) =>
          send(
            `${path}/${action}`,
            "POST",
            { revision: result.run.revision, note },
            expected,
            actor,
          );
        const print = (result, type, expected, actor = token) =>
          send(
            `${path}/print-data?type=${type}&revision=${result.run.revision}`,
            "GET",
            undefined,
            expected,
            actor,
          );
        const first = await decide(draft, "submit", "Please review overtime");
        assert.equal(first.run.status, "pending");
        assert.deepEqual(first.run.allowedActions, ["withdraw"]);
        await decide(first, "approve", undefined, 403);
        await decide(first, "request-changes", "Trying to review", 403);
        await decide(first, "withdraw", "Not my submission", 403, other);
        await decide(first, "withdraw", " ", 400);
        await decide(first, "refresh", undefined, 409);
        const register = await print(first, "register", 200);
        assert.equal(register.run.status, "pending");
        assert.ok(register.preparedBy);
        assert.ok(register.payslips.every(({ payment }) => payment === null));
        await print(first, "acknowledgment", 403);
        await print(first, "acknowledgment", 409, f.token);
        const withdrawn = await decide(
          first,
          "withdraw",
          "Missing overtime records",
        );
        assert.equal(withdrawn.run.status, "draft");
        await send(path, "DELETE", { revision: withdrawn.run.revision }, 409);
        await print(first, "register", 409);
        const second = await decide(withdrawn, "submit", "Overtime confirmed");
        await decide(second, "request-changes", undefined, 400, f.token);
        const returned = await decide(
          second,
          "request-changes",
          "Include bonus",
          200,
          f.token,
        );
        assert.equal(returned.run.reviewNote, "Include bonus");
        assert.equal(returned.run.status, "changesRequested");
        await decide(second, "request-changes", "Stale review", 409, f.token);
        const slip = returned.payslips.find(
          ({ employeeId }) => employeeId === shared.id,
        );
        const edited = await send(
          `${path}/payslips/${slip.id}`,
          "PATCH",
          {
            revision: returned.run.revision,
            action: "component",
            code: "BONUS",
            amountMinor: 125,
          },
          200,
          token,
        );
        assert.equal(edited.run.reviewNote, "Include bonus");
        const third = await decide(edited, "submit", "Bonus included");
        assert.equal(third.run.reviewNote, "Bonus included");
        const approved = await decide(
          third,
          "approve",
          "Reviewed",
          200,
          f.token,
        );
        const finalized = await decide(
          approved,
          "finalize",
          undefined,
          200,
          f.token,
        );
        assert.equal(finalized.run.status, "finalized");
        const packet = await print(finalized, "acknowledgment", 200, f.token);
        assert.equal(
          packet.payslips.find(({ id }) => id === slip.id).payment,
          null,
        );
        await send(
          `${path}/payslips/${slip.id}/payment`,
          "POST",
          input,
          403,
          token,
        );
        const { history } = await send(
          `${path}/history`,
          "GET",
          undefined,
          200,
          token,
        );
        assert.deepEqual(
          history.map(({ action }) => action),
          [
            "generate",
            "submit",
            "withdraw",
            "submit",
            "request-changes",
            "edit",
            "submit",
            "approve",
            "finalize",
          ],
        );
        assert.equal(
          history.find(({ action }) => action === "request-changes").actorId,
          f.owner,
        );
        assert.equal(
          history.find(({ action }) => action === "edit").changes[0].afterMinor,
          125,
        );
        await prepare(
          "UPDATE users SET permissions='{}' WHERE id=?",
          preparer,
        ).run();
        await send(path, "GET", undefined, 403, token);
      },
    );
    await t.test(
      "cancelling preserves the draft and deletion removes it permanently",
      async () => {
        const body = { month: "2026-11", branchId: main };
        const draft = await send(payroll, "POST", body);
        const draftPath = `${payroll}/${draft.run.id}`;
        const slipPath = `${draftPath}/payslips/${draft.payslips[0].id}`;
        const edit = {
          revision: draft.run.revision,
          note: "Created by mistake",
        };
        const stale = { ...edit, revision: draft.run.revision - 1 };
        await send(`${draftPath}/cancel`, "POST", edit, 403, managerToken);
        await send(draftPath, "DELETE", edit, 403, managerToken);
        await send(
          `${draftPath}/cancel`,
          "POST",
          { revision: draft.run.revision },
          400,
        );
        await send(`${draftPath}/cancel`, "POST", stale, 409);
        await send(draftPath, "DELETE", stale, 409);
        await send(
          `${runPath}/cancel`,
          "POST",
          { ...edit, revision: finalized.run.revision },
          409,
        );
        await send(
          runPath,
          "DELETE",
          { revision: finalized.run.revision },
          409,
        );

        const cancelled = await send(`${draftPath}/cancel`, "POST", edit);
        assert.ok(cancelled.run.cancelledAt);
        assert.deepEqual(
          cancelled.payslips,
          draft.payslips.map((payslip) => ({ ...payslip, refundReviews: 0 })),
        );
        assert.equal(
          (await send(slipPath)).run.cancelledAt,
          cancelled.run.cancelledAt,
        );
        const revision = { revision: cancelled.run.revision };
        assert.equal(
          (await send(`${draftPath}/cancel`, "POST", edit)).run.cancelledAt,
          cancelled.run.cancelledAt,
        );
        for (const action of [
          "refresh",
          "recalculate-basic-salary",
          "submit",
          "approve",
          "finalize",
        ])
          await send(`${draftPath}/${action}`, "POST", revision, 409);
        await send(
          slipPath,
          "PATCH",
          {
            ...revision,
            action: "recalculate-basic-salary",
          },
          409,
        );
        assert.ok(
          (await send(payroll)).runs.find(({ id }) => id === draft.run.id)
            .cancelledAt,
        );
        assert.equal(
          await prepare(
            "SELECT cancelled_by FROM payroll_run WHERE id=?",
            draft.run.id,
          ).first("cancelled_by"),
          f.owner,
        );

        const replacement = await send(payroll, "POST", body);
        assert.notEqual(replacement.run.id, draft.run.id);
        assert.equal(replacement.run.cancelledAt, null);
        assert.deepEqual(
          replacement.payslips.map(({ refundReviews }) => refundReviews),
          draft.payslips.map(({ refundReviews }) => refundReviews),
        );
        assert.deepEqual(await send(draftPath, "DELETE", revision), {
          deleted: true,
        });
        await send(draftPath, "GET", undefined, 404);
        assert.equal(
          await prepare(
            "SELECT count(*) AS count FROM payroll_payslip WHERE run_id=?",
            draft.run.id,
          ).first("count"),
          0,
        );
        assert.equal(
          await prepare(
            "SELECT count(*) AS count FROM payroll_payslip_line WHERE payslip_id=?",
            draft.payslips[0].id,
          ).first("count"),
          0,
        );

        await send(`${payroll}/${replacement.run.id}`, "DELETE", {
          revision: replacement.run.revision,
        });
        assert.notEqual(
          (await send(payroll, "POST", body)).run.id,
          replacement.run.id,
        );
      },
    );

    await t.test(
      "salary advances support direct and payroll repayments",
      async () => {
        const path = `${base}/salary-advances`;
        const cashId = f.settings.default_payment_type_id;
        const bankId = "advance-test-bank-usd";
        const rielId = "advance-test-cash-khr";
        const onAccountId = "advance-test-on-account";
        await prepare(
          `INSERT INTO pos_payment_types (id,business_id,name,kind,currency,payment_type_group)
          VALUES (?,?,'Payroll bank','other','USD','Bank'),(?,?,'Cash KHR','cash','KHR','Cash'),(?,?,'On Account','other','USD','On Account')`,
          bankId,
          f.business,
          rielId,
          f.business,
          onAccountId,
          f.business,
        ).run();
        const choices = await send(`${path}/options`);
        assert.ok(
          choices.employees.some(
            ({ id, code }) => id === shared.id && code === "PAY-1",
          ),
        );
        assert.equal(choices.currency, "USD");
        assert.ok(choices.paymentTypes.some(({ id }) => id === cashId));
        assert.ok(!choices.paymentTypes.some(({ id }) => id === onAccountId));
        await send(path, "GET", undefined, 403, managerToken);
        const fields = {
          employeeId: shared.id,
          paymentTypeId: cashId,
          advancedOn: "2026-10-01",
          amountMinor: 8000,
          reason: "Advance for test",
        };
        await send(path, "POST", { ...fields, paymentTypeId: undefined }, 400);
        await send(path, "POST", { ...fields, paymentTypeId: rielId }, 400);
        await send(
          path,
          "POST",
          { ...fields, paymentTypeId: onAccountId },
          400,
        );
        await send(path, "POST", { ...fields, expectedCurrency: "KHR" }, 409);
        await prepare(
          "UPDATE branches SET is_active=1 WHERE business_id=? AND id=?",
          f.business,
          f.branch,
        ).run();
        const temporary = await send(path, "POST", fields, 201);
        assert.equal(temporary.branchId, main);
        assert.equal(temporary.paymentTypeId, cashId);
        assert.equal(temporary.paymentTypeName, "Cash USD");
        const override = await send(
          path,
          "POST",
          { ...fields, branchId: f.branch },
          201,
        );
        assert.equal(override.branchId, f.branch);
        await send(`${path}/${override.id}`, "DELETE", {
          revision: override.revision,
        });
        await prepare(
          "UPDATE branches SET is_active=0 WHERE business_id=? AND id=?",
          f.business,
          f.branch,
        ).run();
        await send(`${path}/${temporary.id}`, "DELETE", {
          revision: temporary.revision,
        });
        await send(`${path}/${temporary.id}`, "GET", undefined, 404);
        // These existing drafts exercise explicit repayment without the new-run deduction calculation.
        const first = await send(payroll, "POST", {
          month: "2026-11",
          branchId: main,
        });
        const second = await send(payroll, "POST", {
          month: "2026-12",
          branchId: main,
        });
        const advance = await send(path, "POST", fields, 201);
        const detailPath = `${path}/${advance.id}`;
        await prepare(
          "UPDATE businesses SET currency='KHR' WHERE id=?",
          f.business,
        ).run();
        const riel = await send(
          path,
          "POST",
          { ...fields, currency: "USD", paymentTypeId: rielId },
          201,
        );
        assert.equal(riel.currency, "KHR");
        assert.equal(riel.paymentTypeName, "Cash KHR");
        await send(`${path}/${riel.id}`, "DELETE", { revision: riel.revision });
        const updated = await send(detailPath, "PATCH", {
          ...fields,
          branchId: main,
          amountMinor: 10000,
          revision: advance.revision,
        });
        assert.equal(updated.currency, "USD");
        await prepare(
          "UPDATE businesses SET currency='USD' WHERE id=?",
          f.business,
        ).run();
        const directPayment = {
          revision: updated.revision,
          method: "direct",
          amountMinor: 1000,
          paidOn: "2026-10-03",
        };
        await send(`${detailPath}/repayments`, "POST", directPayment, 400);
        await send(
          `${detailPath}/repayments`,
          "POST",
          { ...directPayment, paymentTypeId: rielId },
          400,
        );
        const direct = await send(`${detailPath}/repayments`, "POST", {
          ...directPayment,
          paymentTypeId: bankId,
        });
        assert.equal(direct.advance.paidMinor, 1000);
        assert.equal(direct.repayments[0].paymentTypeName, "Payroll bank");
        assert.equal(direct.repayments[0].method, "bank_transfer");
        await send(
          detailPath,
          "DELETE",
          { revision: direct.advance.revision },
          409,
        );
        await send(
          `${detailPath}/repayments`,
          "POST",
          {
            revision: updated.revision,
            method: "direct",
            paymentTypeId: bankId,
            amountMinor: 1000,
            paidOn: "2026-10-03",
          },
          409,
        );
        const reserve = (detail, run, amountMinor, expected = 200) =>
          send(
            `${detailPath}/repayments`,
            "POST",
            {
              revision: detail.advance.revision,
              method: "payroll",
              amountMinor,
              payslipId: run.payslips.find(
                ({ employeeId }) => employeeId === shared.id,
              ).id,
            },
            expected,
          );
        const scheduled = await reserve(direct, first, 2000);
        assert.equal(scheduled.advance.scheduledMinor, 2000);
        assert.equal(scheduled.advance.paidMinor, 1000);
        assert.equal(
          scheduled.repayments.find(({ method }) => method === "payroll")
            .paymentTypeId,
          null,
        );
        const firstPath = `${payroll}/${first.run.id}`;
        const reservedRun = await send(firstPath);
        const submittedFirst = await send(`${firstPath}/submit`, "POST", {
          revision: reservedRun.run.revision,
        });
        await reserve(scheduled, first, 500, 409);
        await send(
          `${detailPath}/repayments/${scheduled.repayments.find(({ method }) => method === "payroll").id}`,
          "DELETE",
          { revision: scheduled.advance.revision },
          409,
        );
        assert.equal(
          (await send(detailPath)).advance.revision,
          scheduled.advance.revision,
        );
        await send(`${firstPath}/cancel`, "POST", {
          note: "Replace draft payroll",
          revision: submittedFirst.run.revision,
        });
        const cancelledFirst = await send(firstPath);
        await send(
          firstPath,
          "DELETE",
          { revision: cancelledFirst.run.revision },
          409,
        );
        const released = await send(detailPath);
        assert.equal(released.advance.scheduledMinor, 0);
        assert.ok(
          released.repayments.some(({ status }) => status === "cancelled"),
        );
        const approvedDeduction = await reserve(released, second, 9000);
        assert.equal(approvedDeduction.advance.scheduledMinor, 9000);
        const target = approvedDeduction.repayments.find(
          ({ status }) => status === "scheduled",
        );
        const removed = await send(
          `${detailPath}/repayments/${target.id}`,
          "DELETE",
          { revision: approvedDeduction.advance.revision },
        );
        assert.equal(removed.advance.scheduledMinor, 0);
        const secondPath = `${payroll}/${second.run.id}`;
        const slipId = second.payslips.find(
          ({ employeeId }) => employeeId === shared.id,
        ).id;
        const payrollSlipPath = `${secondPath}/payslips/${slipId}`;
        const beforeRepayment = await send(payrollSlipPath);
        assert.deepEqual(
          beforeRepayment.outstandingAdvances.map(
            ({ id, remainingMinor, scheduledMinor }) => ({
              id,
              remainingMinor,
              scheduledMinor,
            }),
          ),
          [{ id: advance.id, remainingMinor: 9000, scheduledMinor: 0 }],
        );
        const firstDeduction = {
          action: "advance-repayment",
          revision: beforeRepayment.run.revision,
          advanceId: advance.id,
          advanceRevision: beforeRepayment.outstandingAdvances[0].revision,
          amountMinor: 4000,
        };
        await send(
          payrollSlipPath,
          "PATCH",
          { ...firstDeduction, revision: firstDeduction.revision - 1 },
          409,
        );
        await send(
          payrollSlipPath,
          "PATCH",
          {
            ...firstDeduction,
            advanceRevision: firstDeduction.advanceRevision - 1,
          },
          409,
        );
        const otherAdvance = await send(
          path,
          "POST",
          { ...fields, employeeId: single.id, branchId: main },
          201,
        );
        await send(
          payrollSlipPath,
          "PATCH",
          {
            ...firstDeduction,
            advanceId: otherAdvance.id,
            advanceRevision: otherAdvance.revision,
          },
          400,
        );
        const partial = await send(payrollSlipPath, "PATCH", firstDeduction);
        assert.equal(partial.outstandingAdvances[0].remainingMinor, 9000);
        assert.equal(partial.outstandingAdvances[0].scheduledMinor, 4000);
        assert.equal(partial.payslip.componentAmounts.SALARY_DEDUCTION, 4000);
        const lastDeduction = {
          ...firstDeduction,
          revision: partial.run.revision,
          advanceRevision: partial.outstandingAdvances[0].revision,
        };
        await send(
          payrollSlipPath,
          "PATCH",
          { ...lastDeduction, amountMinor: 5001 },
          400,
        );
        const repaid = await send(payrollSlipPath, "PATCH", {
          ...lastDeduction,
          amountMinor: 5000,
        });
        assert.deepEqual(repaid.outstandingAdvances, []);
        const reservedAgain = await send(detailPath);
        assert.equal(reservedAgain.advance.scheduledMinor, 9000);
        await send(
          `${detailPath}/repayments`,
          "POST",
          {
            revision: reservedAgain.advance.revision,
            method: "direct",
            paymentTypeId: bankId,
            amountMinor: 1,
            paidOn: "2026-10-03",
          },
          400,
        );
        const secondDetail = await send(secondPath);
        const deductionSlip = secondDetail.payslips.find(
          ({ employeeId }) => employeeId === shared.id,
        );
        assert.equal(deductionSlip.componentAmounts.SALARY_DEDUCTION, 9000);
        assert.equal(deductionSlip.netMinor, 52500 - 9000);
        const submitted = await send(`${secondPath}/submit`, "POST", {
          revision: secondDetail.run.revision,
        });
        const approved = await send(`${secondPath}/approve`, "POST", {
          revision: submitted.run.revision,
        });
        await send(`${secondPath}/finalize`, "POST", {
          revision: approved.run.revision,
        });
        assert.equal((await send(detailPath)).advance.paidMinor, 10000);
        assert.equal((await send(`${path}?q=PAY-1&status=paid`)).total, 1);
      },
    );

    await t.test(
      "salary deduction calculation uses eligible balances and respects scheduled manual repayments",
      async () => {
        const advances = `${base}/salary-advances`;
        const paymentTypeId = f.settings.default_payment_type_id;
        const createAdvance = (advancedOn, amountMinor, changes = {}) =>
          send(
            advances,
            "POST",
            {
              employeeId: shared.id,
              branchId: main,
              paymentTypeId,
              advancedOn,
              amountMinor,
              ...changes,
            },
            201,
          );
        const readAdvance = ({ id }) => send(`${advances}/${id}`);
        const oldest = await createAdvance("2026-12-01", 40000);
        const next = await createAdvance("2026-12-02", 20000);
        const future = await createAdvance("2027-02-01", 3000);
        await send(`${advances}/${oldest.id}/repayments`, "POST", {
          method: "direct",
          paymentTypeId,
          amountMinor: 4000,
          paidOn: "2026-12-03",
          revision: oldest.revision,
        });
        const setOtherBranchActive = (active) =>
          prepare(
            "UPDATE branches SET is_active=? WHERE business_id=? AND id=?",
            active,
            f.business,
            f.branch,
          ).run();
        await setOtherBranchActive(1);
        const otherBranch = await createAdvance("2026-11-01", 5000, {
          branchId: f.branch,
        });
        await setOtherBranchActive(0);
        const setCurrency = (currency) =>
          prepare(
            "UPDATE businesses SET currency=? WHERE id=?",
            currency,
            f.business,
          ).run();
        await setCurrency("KHR");
        const otherCurrency = await createAdvance("2026-11-01", 5000, {
          paymentTypeId: "advance-test-cash-khr",
        });
        await setCurrency("USD");

        const generated = await send(payroll, "POST", {
          month: "2027-01",
          branchId: main,
        });
        const runPath = `${payroll}/${generated.run.id}`;
        const sharedPayslip = ({ payslips }) =>
          payslips.find(({ employeeId }) => employeeId === shared.id);
        assert.equal(
          sharedPayslip(generated).componentAmounts.SALARY_DEDUCTION,
          52500,
        );
        assert.equal(sharedPayslip(generated).netMinor, 0);
        assert.equal((await readAdvance(oldest)).advance.scheduledMinor, 36000);
        assert.equal((await readAdvance(next)).advance.scheduledMinor, 16500);
        for (const advance of [otherBranch, otherCurrency, future])
          assert.equal((await readAdvance(advance)).advance.scheduledMinor, 0);

        const recalculate = ({ run }, expected = 200) =>
          send(
            `${runPath}/recalculate-salary-deductions`,
            "POST",
            { revision: run.revision },
            expected,
          );
        const edited = await send(`${runPath}/components`, "PATCH", {
          revision: generated.run.revision,
          payslips: [
            {
              payslipId: sharedPayslip(generated).id,
              amounts: [{ code: "DEDUCTION", amountMinor: 10000 }],
            },
          ],
        });
        await recalculate(generated, 409);
        const reduced = await recalculate(edited);
        assert.equal(
          sharedPayslip(reduced).componentAmounts.SALARY_DEDUCTION,
          42500,
        );
        assert.equal(sharedPayslip(reduced).netMinor, 0);
        assert.equal((await readAdvance(next)).advance.scheduledMinor, 6500);

        const oldestDetail = await readAdvance(oldest);
        const generatedPayment = oldestDetail.repayments.find(
          ({ status }) => status === "scheduled",
        );
        const removed = await send(
          `${advances}/${oldest.id}/repayments/${generatedPayment.id}`,
          "DELETE",
          { revision: oldestDetail.advance.revision },
        );
        const manual = await send(
          `${advances}/${oldest.id}/repayments`,
          "POST",
          {
            method: "payroll",
            payslipId: sharedPayslip(reduced).id,
            amountMinor: 20000,
            revision: removed.advance.revision,
          },
        );
        const manualId = manual.repayments.find(
          ({ status }) => status === "scheduled",
        ).id;
        const recalculated = await recalculate(await send(runPath));
        const repeated = await recalculate(recalculated);
        assert.equal(
          sharedPayslip(repeated).componentAmounts.SALARY_DEDUCTION,
          40000,
        );
        assert.equal(sharedPayslip(repeated).netMinor, 2500);
        assert.deepEqual(
          (await readAdvance(oldest)).repayments
            .filter(({ status }) => status === "scheduled")
            .map(({ id }) => id),
          [manualId],
        );
        assert.equal(
          (await readAdvance(next)).repayments.filter(
            ({ status }) => status === "scheduled",
          ).length,
          1,
        );

        const submitted = await send(`${runPath}/submit`, "POST", {
          revision: repeated.run.revision,
        });
        const approved = await send(`${runPath}/approve`, "POST", {
          revision: submitted.run.revision,
        });
        const finalized = await send(`${runPath}/finalize`, "POST", {
          revision: approved.run.revision,
        });
        assert.equal((await readAdvance(oldest)).advance.paidMinor, 24000);
        assert.equal((await readAdvance(next)).advance.paidMinor, 20000);
        await recalculate(finalized, 409);
      },
    );

    await t.test(
      "payroll attendance shows all dates and refreshes counts after adjustment",
      async () => {
        const shiftSettings = `${base}/settings/shifts?branchId=${main}`;
        const settings = await send(shiftSettings);
        const shifts = await send(
          shiftSettings,
          "POST",
          {
            revision: settings.revision,
            name: "Morning",
            startTime: "08:00",
            endTime: "12:00",
            endsNextDay: false,
            isActive: true,
          },
          201,
        );
        const shiftId = shifts.items[0].id;
        const attendancePath = `${singlePath}/attendance`;
        const empty = await send(attendancePath);
        assert.equal(empty.days.length, 31);
        assert.equal(empty.days.at(0).date, "2026-05-01");
        assert.equal(empty.days.at(-1).date, "2026-05-31");
        assert.equal(empty.shiftColumns[0].name, "Morning");
        const postMark = (workDate, status, revision = null) =>
          send(`${base}/attendance`, "PUT", {
            branchId: main,
            employeeId: single.id,
            workDate,
            revision,
            dayOff: false,
            marksOnly: true,
            backfill: true,
            shifts: [{ shiftId, status }],
          });
        await postMark("2026-05-02", "present");
        await postMark("2026-05-03", "absent");
        const before = await send(attendancePath);
        assert.equal(before.days[1].day.shifts[0].status, "present");
        assert.equal(before.days[2].day.status, "absent");
        assert.deepEqual((await send(`${runPath}/attendance`))[singleSlip.id], {
          present: 1,
          absent: 1,
        });
        await postMark("2026-05-03", "present", before.days[2].day.revision);
        assert.deepEqual((await send(`${runPath}/attendance`))[singleSlip.id], {
          present: 2,
          absent: 0,
        });
        const current = await send(attendancePath);
        const dates = [current.days[1], current.days[2], current.days[3]].map(
          ({ date, day }) => ({
            workDate: date,
            revision: day.revision,
          }),
        );
        const path = `${base}/attendance/bulk-dates`;
        const bulk = {
          branchId: main,
          employeeId: single.id,
          shiftId,
          status: "absent",
          dates,
        };
        await send(path, "POST", { ...bulk, dates: [dates[0], dates[0]] }, 400);
        await send(
          path,
          "POST",
          {
            ...bulk,
            dates: [dates[0], { ...dates[1], revision: "stale" }, dates[2]],
          },
          409,
        );
        assert.deepEqual((await send(`${runPath}/attendance`))[singleSlip.id], {
          present: 2,
          absent: 0,
        });
        assert.deepEqual(await send(path, "POST", bulk), { saved: 3 });
        const changed = await send(attendancePath);
        assert.deepEqual(
          changed.days.slice(1, 4).map(({ day }) => day.shifts[0].status),
          ["absent", "absent", "absent"],
        );
        assert.deepEqual((await send(`${runPath}/attendance`))[singleSlip.id], {
          present: 0,
          absent: 3,
        });
        await send(path, "POST", {
          ...bulk,
          status: "day_off",
          dates: [
            {
              workDate: changed.days[3].date,
              revision: changed.days[3].day.revision,
            },
          ],
        });
        assert.equal(
          (await send(attendancePath)).days[3].day.status,
          "day_off",
        );
      },
    );
    await t.test(
      "employees can be excluded from payroll without removing POS commission records",
      async () => {
        assert.equal(
          (await send(`${base}/${shared.id}`)).allowPayrollGeneration,
          true,
        );
        const employee = await send(
          base,
          "POST",
          {
            employeeCode: "PAY-EXCLUDED",
            employeeName: "Excluded employee",
            branchIds: [main],
            basicSalary: 100,
            allowPayrollGeneration: false,
          },
          201,
        );
        const employeePath = `${base}/${employee.id}`;
        const updateInclusion = async (value, expected = 200) => {
          const { revision } = await send(employeePath);
          return send(
            employeePath,
            "PATCH",
            { revision, allowPayrollGeneration: value },
            expected,
          );
        };
        assert.equal((await send(employeePath)).allowPayrollGeneration, false);
        await send(employeePath, "PATCH", {
          revision: employee.revision,
          note: "Other profile edit",
        });
        assert.equal((await send(employeePath)).allowPayrollGeneration, false);
        await updateInclusion("false", 400);
        const branch = {
          employeeId: employee.id,
          branchId: main,
          profileId: "payroll-workflow-main-register",
        };
        await earn(
          "excluded-standard",
          "2027-04-03T00:00:00Z",
          "USD",
          "4000",
          "standard_rate",
          600,
          branch,
        );
        await earn(
          "excluded-ot",
          "2027-04-03T00:00:00Z",
          "USD",
          "4000",
          "ot_rate",
          300,
          branch,
        );
        const draft = await send(payroll, "POST", {
          month: "2027-04",
          branchId: main,
        });
        const path = `${payroll}/${draft.run.id}`;
        const slipFor = (result) =>
          result.payslips.find(({ employeeId }) => employeeId === employee.id);
        const action = (result, name, expected = 200, note) =>
          send(
            `${path}/${name}`,
            "POST",
            { revision: result.run.revision, note },
            expected,
          );
        assert.equal(slipFor(draft), undefined);
        await updateInclusion(true);
        assert.equal((await send(employeePath)).allowPayrollGeneration, true);
        const included = await action(draft, "refresh");
        const employeeSlip = slipFor(included);
        assert.deepEqual(employeeSlip.componentAmounts, {
          BASIC_SALARY: 10000,
          STANDARD_COMMISSION: 600,
          OT_COMMISSION: 300,
        });
        const submitted = await action(included, "submit");
        await updateInclusion(false);
        await action(submitted, "approve", 409);
        const returned = await action(
          submitted,
          "request-changes",
          200,
          "Employee opted out of payroll",
        );
        const refreshed = await action(returned, "refresh");
        assert.equal(slipFor(refreshed), undefined);
        assert.equal(refreshed.payslips.length, draft.payslips.length);
        await send(
          `${path}/payslips/${employeeSlip.id}`,
          "GET",
          undefined,
          404,
        );
        const report = await send(
          `${path}/print-data?type=register&revision=${refreshed.run.revision}`,
        );
        assert.equal(slipFor(report), undefined);
        assert.equal(
          await prepare(
            "SELECT count(*) AS count FROM sale_product_commission WHERE business_id=? AND employee_id=?",
            f.business,
            employee.id,
          ).first("count"),
          2,
        );
        const ready = await action(refreshed, "submit");
        const approved = await action(ready, "approve");
        assert.equal(slipFor(await action(approved, "finalize")), undefined);
      },
    );
  });
}
