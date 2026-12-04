// Imported by the POS API harness so these cases use its isolated D1 runtime.
export function customerCreditCases({
  test,
  assert,
  prepare,
  db: database,
  fixture,
  request,
  status,
  setup,
  randomUUID,
  account,
  login,
  start,
  write,
  read,
}) {
  const db = () => database();
  async function customerFixture(name) {
    const f = await fixture(name);
    const call = (
      path = "",
      method = "GET",
      body,
      expected = 200,
      key,
      token = f.token,
    ) =>
      request(
        setup + "/customers/" + customer.id + path,
        token,
        method,
        body,
        key,
      ).then((response) => status(response, expected));
    const customer = await status(
      await request(setup + "/customers", f.token, "POST", {
        name: "Credit customer",
        email: name + "@example.test",
        allow_credit: true,
      }),
      201,
    );
    const type = async (group, currency = "USD") =>
      status(
        await request(setup + "/payment-types", f.token, "POST", {
          name: group + " " + currency,
          payment_type_group: group,
          currency,
        }),
        201,
      );
    const onAccount = await type("On Account"),
      onAccountKHR = await type("On Account", "KHR"),
      foc = await type("FOC");
    async function invoice(
      amount,
      currency = "USD",
      paymentType = onAccount,
      options = {},
    ) {
      const id = randomUUID(),
        payment = randomUUID();
      await prepare(
        `INSERT INTO sales(id,business_id,branch_id,status,business_date,currency,secondary_exchange_rate,tax_mode,tax_rate_bps,
        subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,created_at,created_by,updated_at,updated_by,settled_at,origin)
        VALUES(?,?,?,'paid','2026-12-01',?,'4000','disabled',0,?,0,?,?,'Credit customer','{}','2026-12-01T00:00:00Z',?,'2026-12-01T00:00:00Z',?,'2026-12-01T01:00:00Z','admin')`,
        id,
        f.business,
        f.branch,
        currency,
        amount,
        amount,
        options.customer_id ?? customer.id,
        f.owner,
        f.owner,
      ).run();
      await prepare(
        `INSERT INTO sale_payments(id,sale_id,line_number,payment_type_id,payment_type_name,payment_kind,currency,entry_type,amount_minor)
        VALUES(?,?,1,?,?,'other',?,'tender',?)`,
        payment,
        id,
        paymentType.id,
        paymentType.name,
        currency,
        amount,
      ).run();
      return { id, payment };
    }
    const repay = (
      allocations,
      extra = {},
      expected = 201,
      key = randomUUID(),
    ) =>
      call(
        "/repayments",
        "POST",
        {
          currency: "USD",
          payment_type_id: f.settings.default_payment_type_id,
          payment_date: "2026-12-01",
          allocations,
          ...extra,
        },
        expected,
        key,
      );
    return {
      ...f,
      customer,
      call,
      invoice,
      repay,
      onAccount,
      onAccountKHR,
      foc,
    };
  }

  test("Customer credit migration backfills existing payments once without treating FOC as debt", async () => {
    assert.equal(
      await prepare(
        "SELECT balance_minor FROM customer_credit_balances WHERE customer_id='credit-backfill-customer' AND currency='USD'",
      ).first("balance_minor"),
      600,
    );
    assert.equal(
      await prepare(
        "SELECT payment_type_group FROM sale_payments WHERE id='credit-backfill-one'",
      ).first("payment_type_group"),
      "On Account",
    );
    assert.equal(
      await prepare(
        "SELECT payment_type_group FROM sale_payments WHERE id='credit-backfill-two'",
      ).first("payment_type_group"),
      "FOC",
    );
  });

  test("Customer credit summary and detail count only On Account, freeze payment groups and keep currencies separate", async () => {
    const f = await customerFixture("customer-credit-summary");
    const first = await f.invoice(6000),
      free = await f.invoice(1000, "USD", f.foc);
    await f.invoice(40000, "KHR", f.onAccountKHR);
    assert.equal(
      await prepare(
        "SELECT payment_type_group FROM sale_payments WHERE id=?",
        first.payment,
      ).first("payment_type_group"),
      "On Account",
    );
    await prepare(
      "UPDATE pos_payment_types SET payment_type_group='Other' WHERE id=?",
      f.onAccount.id,
    ).run();
    const rows = await status(
      await request(setup + "/customers", f.token),
      200,
    );
    const row = rows.customers.find((row) => row.id === f.customer.id);
    assert.deepEqual(row.total_credit_minor, { USD: 6000, KHR: 40000 });
    assert.deepEqual(
      (await f.call()).total_credit_minor,
      row.total_credit_minor,
    );
    const detail = await f.call("/detail");
    assert.equal(detail.customer.email, f.customer.email);
    assert.equal(
      detail.statistics.find((row) => row.currency === "USD").total_spend_minor,
      7000,
    );
    assert.equal(
      detail.statistics.find((row) => row.currency === "USD").visit_count,
      2,
    );
    assert.ok(detail.statistics[0].last_visit);
    const invoices = await f.call("/credit-invoices");
    assert.equal(invoices.invoices.length, 2);
    assert.ok(!invoices.invoices.some((row) => row.sale_id === free.id));
    assert.equal(
      (await f.call("/credit-invoices?currency=KHR")).invoices[0].balance_minor,
      40000,
    );
    assert.ok(
      !detail.repayment_payment_types.some((type) =>
        ["On Account", "FOC"].includes(type.payment_type_group),
      ),
    );
  });

  test("Customer credit repayments allocate partial amounts across invoices, replay once and void with a reason", async () => {
    const f = await customerFixture("customer-credit-repayment"),
      one = await f.invoice(6000),
      two = await f.invoice(3000);
    const key = randomUUID(),
      allocations = [
        { sale_id: one.id, amount_minor: 2000 },
        { sale_id: two.id, amount_minor: 1000 },
      ];
    const repayment = await f.repay(
      allocations,
      { reference: "Transfer 123", note: "First installment" },
      201,
      key,
    );
    const replay = await f.repay(
      [...allocations].reverse(),
      { reference: "Transfer 123", note: "First installment" },
      200,
      key,
    );
    assert.equal(replay.id, repayment.id);
    assert.equal((await f.call()).total_credit_minor.USD, 6000);
    const invoices = (await f.call("/credit-invoices")).invoices;
    assert.equal(
      invoices.find((row) => row.sale_id === one.id).balance_minor,
      4000,
    );
    assert.equal(
      invoices.find((row) => row.sale_id === two.id).balance_minor,
      2000,
    );
    assert.equal(
      (await f.call("/repayments")).repayments[0].allocations.length,
      2,
    );
    await f.repay([{ sale_id: one.id, amount_minor: 1 }], {}, 409, key);
    await f.call(
      "/repayments/" + repayment.id + "/void",
      "POST",
      { reason: "" },
      400,
    );
    const voided = await f.call(
      "/repayments/" + repayment.id + "/void",
      "POST",
      { reason: "Duplicate bank receipt" },
    );
    assert.equal(voided.status, "void");
    assert.equal(voided.void_reason, "Duplicate bank receipt");
    await f.call("/repayments/" + repayment.id + "/void", "POST", {
      reason: "Retry",
    });
    assert.equal((await f.call()).total_credit_minor.USD, 9000);
    assert.equal((await f.call("/repayments")).repayments.length, 1);
    assert.equal(
      await prepare(
        "SELECT COUNT(*) AS count FROM customer_repayments WHERE business_id=?",
        f.business,
      ).first("count"),
      1,
    );
  });

  test("Customer credit rejects overpayment, mismatched allocation totals, currencies, duplicate invoices and concurrent over-allocation atomically", async () => {
    const f = await customerFixture("customer-credit-validation"),
      one = await f.invoice(6000);
    await f.repay([{ sale_id: one.id, amount_minor: 6001 }], {}, 409);
    await f.repay(
      [{ sale_id: one.id, amount_minor: 10 }],
      { amount_minor: 20 },
      400,
    );
    await f.repay(
      [
        { sale_id: one.id, amount_minor: 10 },
        { sale_id: one.id, amount_minor: 10 },
      ],
      {},
      400,
    );
    await f.repay([], {}, 400);
    await f.repay(
      [{ sale_id: one.id, amount_minor: 10 }],
      { payment_type_id: f.onAccount.id },
      400,
    );
    await f.repay(
      [{ sale_id: one.id, amount_minor: 10 }],
      { payment_type_id: f.onAccountKHR.id, currency: "KHR" },
      400,
    );
    await f.repay(
      [{ sale_id: one.id, amount_minor: 10 }],
      { payment_date: "2999-01-01" },
      400,
    );
    await f.repay([{ sale_id: one.id, amount_minor: 1.5 }], {}, 400);
    const body = {
      currency: "USD",
      payment_type_id: f.settings.default_payment_type_id,
      payment_date: "2026-12-01",
      allocations: [{ sale_id: one.id, amount_minor: 4000 }],
    };
    const results = await Promise.all([
      request(
        setup + "/customers/" + f.customer.id + "/repayments",
        f.token,
        "POST",
        body,
        randomUUID(),
      ),
      request(
        setup + "/customers/" + f.customer.id + "/repayments",
        f.token,
        "POST",
        body,
        randomUUID(),
      ),
    ]);
    assert.deepEqual(results.map((row) => row.status).sort(), [201, 409]);
    await Promise.all(results.map((row) => row.arrayBuffer()));
    assert.equal((await f.call()).total_credit_minor.USD, 2000);
    assert.equal((await f.call("/repayments")).repayments.length, 1);
  });

  test("Customer credit database guards and routes isolate tenants, customers, roles and disabled pages", async () => {
    const f = await customerFixture("customer-credit-scope"),
      other = await customerFixture("customer-credit-foreign");
    const foreign = await other.invoice(5000),
      own = await f.invoice(2000);
    await f.call("/detail", "GET", undefined, 404, undefined, other.token);
    await f.call("/repayments", "GET", undefined, 404, undefined, other.token);
    await f.repay([{ sale_id: foreign.id, amount_minor: 100 }], {}, 409);
    const second = await status(
      await request(setup + "/customers", f.token, "POST", {
        name: "Other customer",
      }),
      201,
    );
    const body = {
      currency: "USD",
      payment_type_id: f.settings.default_payment_type_id,
      payment_date: "2026-12-01",
      allocations: [{ sale_id: own.id, amount_minor: 100 }],
    };
    await status(
      await request(
        setup + "/customers/" + second.id + "/repayments",
        f.token,
        "POST",
        body,
        randomUUID(),
      ),
      409,
    );
    await account(f.business + "-editor", f.business, "editor");
    const editor = (
      await status(
        await request("/api/auth/login", null, "POST", {
          email: f.business + "-editor@example.test",
          passwordProof: (await import("node:crypto"))
            .pbkdf2Sync(
              "fixture-password",
              "angkor-emenu:client-pbkdf2-sha256-v1:" +
                f.business +
                "-editor@example.test",
              120000,
              32,
              "sha256",
            )
            .toString("hex"),
          authVersion: "client-pbkdf2-sha256-v1",
        }),
        200,
      )
    ).token;
    await f.call("/detail", "GET", undefined, 403, undefined, editor);
    await prepare(
      "UPDATE businesses SET disabled_control_pages_json='[\"posCustomers\"]' WHERE id=?",
      f.business,
    ).run();
    await f.call("/detail", "GET", undefined, 403);
    await f.call("/repayments", "POST", body, 403, randomUUID());
    await assert.rejects(
      prepare(
        "INSERT INTO customer_credit_balances(business_id,customer_id,currency) VALUES(?,?,?)",
        other.business,
        f.customer.id,
        "USD",
      ).run(),
      /FOREIGN KEY/,
    );
  });

  test("Customer credit tracks reopened payments, refunds, customer transfers and cascade deletes without losing audit history", async () => {
    const f = await customerFixture("customer-credit-changes"),
      one = await f.invoice(6000);
    const payment = await f.repay([{ sale_id: one.id, amount_minor: 1000 }]);
    await assert.rejects(
      prepare(
        "UPDATE sale_payments SET cancelled_at_revision=1 WHERE id=?",
        one.payment,
      ).run(),
      /CUSTOMER_CREDIT_ALLOCATED/,
    );
    await assert.rejects(
      prepare("UPDATE sales SET status='cancelled' WHERE id=?", one.id).run(),
      /CUSTOMER_CREDIT_ALLOCATED/,
    );
    await f.call("", "DELETE", undefined, 409);
    await f.call("/repayments/" + payment.id + "/void", "POST", {
      reason: "Refund customer first",
    });
    await prepare(
      "UPDATE sale_payments SET cancelled_at_revision=1 WHERE id=?",
      one.payment,
    ).run();
    assert.equal((await f.call()).total_credit_minor.USD, 0);
    await prepare(
      "UPDATE sale_payments SET cancelled_at_revision=NULL WHERE id=?",
      one.payment,
    ).run();
    assert.equal((await f.call()).total_credit_minor.USD, 6000);
    await assert.rejects(
      prepare(
        "UPDATE customer_repayments SET amount_minor=2 WHERE id=?",
        payment.id,
      ).run(),
      /CUSTOMER_CREDIT_IMMUTABLE/,
    );
    const disposable = await f.invoice(2500);
    await prepare("DELETE FROM sales WHERE id=?", disposable.id).run();
    assert.equal(
      (await f.call()).total_credit_minor.USD,
      6000,
      "cascade delete subtracts exactly once",
    );
    const another = await status(
      await request(setup + "/customers", f.token, "POST", {
        name: "Transferred customer",
      }),
      201,
    );
    await prepare(
      "UPDATE sales SET customer_id=? WHERE id=?",
      another.id,
      one.id,
    ).run();
    assert.equal((await f.call()).total_credit_minor.USD, 0);
    const transferred = await status(
      await request(setup + "/customers/" + another.id, f.token),
      200,
    );
    assert.equal(transferred.total_credit_minor.USD, 6000);
    assert.deepEqual(
      (await prepare("PRAGMA foreign_key_check").all()).results,
      [],
    );
  });

  test("Customer credit native checkout, retry and reversal use the same projection without changing the POS client", async () => {
    const f = await customerFixture("customer-credit-native");
    const profile = await f.profile("Credit register", {
      require_working_day: false,
      cashier_shift_enabled: false,
      payment_types: [
        {
          id: f.settings.default_payment_type_id,
          currency: "USD",
          allow_cash_float: false,
        },
        { id: f.onAccount.id, currency: "USD", allow_cash_float: false },
      ],
    });
    const token = await start(profile, f.discovery);
    const sale = await write(token, "/sales", {
      customer_id: f.customer.id,
      lines: [f.line],
    });
    const body = {
      revision: sale.revision,
      expected_total_minor: sale.total_minor,
      payments: [
        {
          payment_type_id: f.onAccount.id,
          currency: "USD",
          amount_minor: sale.total_minor,
        },
      ],
    };
    const key = randomUUID(),
      paid = await write(
        token,
        "/sales/" + sale.id + "/checkout",
        body,
        200,
        key,
      );
    await write(token, "/sales/" + sale.id + "/checkout", body, 200, key);
    assert.equal((await f.call()).total_credit_minor.USD, sale.total_minor);
    const repayment = await f.repay([{ sale_id: sale.id, amount_minor: 50 }]);
    await write(
      token,
      "/sales/" + sale.id + "/reverse",
      { reason: "Refund", revision: paid.revision },
      409,
    );
    await f.call("/repayments/" + repayment.id + "/void", "POST", {
      reason: "Reverse allocation before refund",
    });
    await prepare(
      "UPDATE pos_payment_types SET payment_type_group='Other' WHERE id=?",
      f.onAccount.id,
    ).run();
    const reversed = await write(token, "/sales/" + sale.id + "/reverse", {
      reason: "Refund",
      revision: paid.revision,
    });
    assert.equal((await f.call()).total_credit_minor.USD, 0);
    assert.equal((await f.call("/credit-invoices")).invoices.length, 0);
    assert.equal(
      await prepare(
        "SELECT payment_type_group FROM sale_payments WHERE sale_id=?",
        reversed.id,
      ).first("payment_type_group"),
      "On Account",
    );
    assert.equal((await f.call("/detail")).statistics[0].total_spend_minor, 0);
  });

  test("Customer credit keeps invoice pagination accurate and includes posted credit on partially paid admin invoices", async () => {
    const f = await customerFixture("customer-credit-pages");
    const invoices = [];
    for (let i = 0; i < 4; i++) invoices.push(await f.invoice(1000));
    await prepare(
      "UPDATE sales SET status='submitted' WHERE id=?",
      invoices[0].id,
    ).run();
    assert.equal((await f.call()).total_credit_minor.USD, 4000);
    await f.repay([{ sale_id: invoices[0].id, amount_minor: 1000 }]);
    const page1 = await f.call("/credit-invoices?page_size=2&page=1"),
      page2 = await f.call("/credit-invoices?page_size=2&page=2");
    assert.equal(page1.invoices.length, 2);
    assert.equal(page1.has_more, true);
    assert.equal(page2.invoices.length, 1);
    assert.equal(page2.has_more, false);
    assert.ok(
      ![...page1.invoices, ...page2.invoices].some(
        (row) => row.sale_id === invoices[0].id,
      ),
    );
    assert.equal((await f.call("/detail")).statistics[0].visit_count, 3);
    await prepare(
      "UPDATE sales SET status='paid' WHERE id=?",
      invoices[0].id,
    ).run();
    assert.equal(
      (await f.call("/detail")).statistics[0].visit_count,
      4,
      "settling a partial invoice preserves its prior credit repayments",
    );
    assert.equal((await f.call()).total_credit_minor.USD, 3000);
  });

  test("Customer credit retains customer audit history but permits an entire tenant deletion without affecting another tenant", async () => {
    const f = await customerFixture("customer-credit-delete"),
      other = await customerFixture("customer-credit-delete-other");
    const one = await f.invoice(1000),
      foreign = await other.invoice(5000);
    await f.repay([{ sale_id: one.id, amount_minor: 500 }]);
    await f.call("", "DELETE", undefined, 409);
    await prepare("DELETE FROM businesses WHERE id=?", f.business).run();
    for (const table of [
      "customer_credit_balances",
      "customer_repayments",
      "customer_repayment_allocations",
    ])
      assert.equal(
        await prepare(
          "SELECT COUNT(*) AS n FROM " + table + " WHERE business_id=?",
          f.business,
        ).first("n"),
        0,
      );
    assert.equal((await other.call()).total_credit_minor.USD, 5000);
    assert.deepEqual(
      (await prepare("PRAGMA foreign_key_check").all()).results,
      [],
    );
  });
}
