export function productServiceCases({
  test,
  assert,
  prepare,
  fixture,
  request,
  status,
  start,
  read,
}) {
  const types = [
    "standard",
    "raw_material",
    "recipe_item",
    "finished_product",
    "bundle",
    "service",
    "voucher",
  ];
  const fields = (f) => ({
    nameKm: "Service product",
    categoryId: f.business + "_category",
    revenueGroup: "general",
    priceCents: 20,
  });
  const detail = async (f, id) =>
    (
      await status(
        await request("/api/admin/catalog?productId=" + id, f.token),
        200,
      )
    ).products[0];
  test("Product type filter pages matching products before returning rows and isolates tenants", async () => {
    const f = await fixture("product-type-filter"),
      other = await fixture("product-type-filter-other");
    await prepare(
      `WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<45)
      INSERT INTO products(id,business_id,category_id,name,slug,product_type,is_active,deleted_at,price_cents)
      SELECT ?||i,?,?,printf('Product %04d',i),'type-'||i,CASE WHEN i%2=1 THEN 'service' ELSE 'standard' END,
        CASE WHEN i=1 THEN 0 ELSE 1 END,CASE WHEN i=45 THEN CURRENT_TIMESTAMP ELSE NULL END,0 FROM n`,
      f.business + "-",
      f.business,
      f.business + "_category",
    ).run();
    await prepare(
      "UPDATE products SET product_type='service' WHERE id=?",
      other.product,
    ).run();
    const list = async (query) =>
      status(await request("/api/admin/products?" + query, f.token), 200);
    const first = await list("product_type=service"),
      next = await list("product_type=service&page=2");
    assert.equal(first.total, 22);
    assert.equal(first.products.length, 20);
    assert.equal(first.has_more, true);
    assert.equal(next.total, 22);
    assert.equal(next.products.length, 2);
    assert.equal(next.has_more, false);
    assert.ok(
      [...first.products, ...next.products].every(
        (row) => row.productType === "service" && row.id !== other.product,
      ),
    );
    assert.equal(
      new Set([...first.products, ...next.products].map((row) => row.id)).size,
      22,
    );
    assert.equal((await list("product_type=standard")).total, 23);
    assert.equal((await list("product_type=service&active=1")).total, 21);
    assert.equal(
      (await list("product_type=service&q=0001")).products.length,
      1,
    );
    assert.equal(
      (
        await list(
          "product_type=service&category_id=" + other.business + "_category",
        )
      ).total,
      0,
    );
    for (const type of types) await list("product_type=" + type);
    for (const type of ["invalid", "SERVICE", "service' OR 1=1--"])
      await status(
        await request(
          "/api/admin/products?product_type=" + encodeURIComponent(type),
          f.token,
        ),
        400,
      );
    const plan = await prepare(
      `EXPLAIN QUERY PLAN SELECT id FROM products WHERE business_id=? AND product_type='service' AND deleted_at IS NULL
      ORDER BY COALESCE(NULLIF(name_km,''),name) COLLATE NOCASE,id LIMIT 20`,
      f.business,
    ).all();
    assert.ok(
      plan.results.some((row) =>
        row.detail.includes("idx_products_visible_type_order"),
      ),
    );
    assert.ok(!plan.results.some((row) => row.detail.includes("TEMP B-TREE")));
  });
  test("Product service bulk edit updates both fields atomically, clears minutes and refreshes filtered totals", async () => {
    const f = await fixture("product-service-bulk"),
      other = await fixture("product-service-bulk-other");
    const second = f.business + "-second";
    await prepare(
      "INSERT INTO products(id,business_id,category_id,name,slug,price_cents) VALUES(?,?,?,'Second','second',0)",
      second,
      f.business,
      f.business + "_category",
    ).run();
    const ids = [f.product, second];
    const send = async (changes, expected = 200, productIds = ids) =>
      status(
        await request("/api/admin/products/bulk-actions", f.token, "POST", {
          action: "bulk-edit",
          productIds,
          changes,
        }),
        expected,
      );
    const count = async () =>
      (
        await status(
          await request("/api/admin/products?product_type=service", f.token),
          200,
        )
      ).total;
    assert.equal(await count(), 0);
    await send([
      { field: "product_type", value: "service" },
      { field: "service_duration_min", value: 60 },
    ]);
    assert.equal(await count(), 2);
    const listed = await status(await request('/api/admin/products?product_type=service', f.token), 200);
    assert.equal(listed.products.length, 2);
    assert.ok(listed.products.every(row => row.productType === 'service' && row.serviceDurationMin === 60));
    for (const id of ids) {
      const row = await detail(f, id);
      assert.equal(row.productType, "service");
      assert.equal(row.serviceDurationMin, 60);
    }
    for (const value of ["wrong", "", null, true, 1])
      await send(
        [
          { field: "service_duration_min", value: 90 },
          { field: "product_type", value },
        ],
        400,
      );
    for (const value of [0, -1, 1.5, "60", true, Number.MAX_SAFE_INTEGER + 1])
      await send(
        [
          { field: "product_type", value: "voucher" },
          { field: "service_duration_min", value },
        ],
        400,
      );
    for (const id of ids) {
      const row = await detail(f, id);
      assert.equal(row.productType, "service");
      assert.equal(row.serviceDurationMin, 60);
    }
    await send([{ field: "product_type", value: "bundle" }], 400, [
      f.product,
      other.product,
    ]);
    assert.equal((await detail(f, f.product)).productType, "service");
    assert.equal((await detail(other, other.product)).productType, "standard");
    await send([{ field: "service_duration_min", value: null }]);
    for (const id of ids)
      assert.equal((await detail(f, id)).serviceDurationMin, null);
    for (const productType of types)
      await send([{ field: "product_type", value: productType }]);
    await send([{ field: "service_duration_min", value: "" }]);
    assert.equal((await detail(f, second)).serviceDurationMin, null);
  });
  test("Product service fields default to standard and support all seven types with optional minute durations", async () => {
    const f = await fixture("product-service-defaults");
    const post = async (extra) =>
      status(
        await request("/api/admin/products", f.token, "POST", {
          ...fields(f),
          ...extra,
        }),
        201,
      );
    const basic = await post({});
    assert.equal((await detail(f, basic.id)).productType, "standard");
    assert.equal((await detail(f, basic.id)).serviceDurationMin, null);
    for (const productType of types) {
      const saved = await post({ productType, serviceDurationMin: 60 });
      const item = await detail(f, saved.id);
      assert.equal(item.productType, productType);
      assert.equal(item.serviceDurationMin, 60);
    }
    const item = (
      await status(await request("/api/admin/products?q=Service", f.token), 200)
    ).products.find((row) => row.id === basic.id);
    assert.equal(item.productType, "standard");
    assert.equal(item.serviceDurationMin, null);
    const legacy = await prepare(
      "SELECT product_type,service_duration_min FROM products WHERE id=?",
      f.product,
    ).first();
    assert.deepEqual(legacy, {
      product_type: "standard",
      service_duration_min: null,
    });
    const native = await start(await f.profile("Service catalog"), f.discovery);
    const catalog = (await read(native, "/catalog")).products;
    assert.equal(
      catalog.find((row) => row.id === basic.id).product_type,
      "standard",
    );
    assert.ok(
      catalog.some(
        (row) =>
          row.product_type === "service" && row.service_duration_min === 60,
      ),
    );
  });
  test("Product service fields preserve omitted values, allow clearing duration and enforce tenant ownership", async () => {
    const f = await fixture("product-service-edits"),
      other = await fixture("product-service-other");
    const product = await status(
      await request("/api/admin/products", f.token, "POST", {
        ...fields(f),
        productType: "service",
        serviceDurationMin: 90,
      }),
      201,
    );
    const path = "/api/admin/products/" + product.id;
    await status(
      await request(path, f.token, "PUT", {
        ...fields(f),
        nameKm: "Older client edit",
      }),
      200,
    );
    let item = await detail(f, product.id);
    assert.equal(item.productType, "service");
    assert.equal(item.serviceDurationMin, 90);
    await status(
      await request(path, f.token, "PUT", {
        ...fields(f),
        serviceDurationMin: null,
      }),
      200,
    );
    item = await detail(f, product.id);
    assert.equal(item.productType, "service");
    assert.equal(item.serviceDurationMin, null);
    await status(
      await request(path, f.token, "PUT", {
        ...fields(f),
        product_type: "bundle",
        service_duration_min: 30,
      }),
      200,
    );
    item = await detail(f, product.id);
    assert.equal(item.productType, "bundle");
    assert.equal(item.serviceDurationMin, 30);
    await status(
      await request(path, other.token, "PUT", {
        ...fields(other),
        productType: "voucher",
        serviceDurationMin: 10,
      }),
      404,
    );
    assert.equal((await detail(f, product.id)).productType, "bundle");
  });
  test("Product service fields reject invalid types and durations without changing saved values", async () => {
    const f = await fixture("product-service-validation"),
      body = { ...fields(f), productType: "service", serviceDurationMin: 45 };
    const product = await status(
      await request("/api/admin/products", f.token, "POST", body),
      201,
    );
    const path = "/api/admin/products/" + product.id;
    for (const change of [
      ...["invalid", "", null, 1, true].map((productType) => ({ productType })),
      ...[-1, 0, 1.5, "60", true, {}, Number.MAX_SAFE_INTEGER + 1].map(
        (serviceDurationMin) => ({ serviceDurationMin }),
      ),
    ]) {
      await status(
        await request("/api/admin/products", f.token, "POST", {
          ...body,
          ...change,
        }),
        400,
      );
      await status(
        await request(path, f.token, "PUT", { ...body, ...change }),
        400,
      );
    }
    const item = await detail(f, product.id);
    assert.equal(item.productType, "service");
    assert.equal(item.serviceDurationMin, 45);
    await status(
      await request(path, f.token, "PUT", {
        ...fields(f),
        serviceDurationMin: "",
      }),
      200,
    );
    assert.equal((await detail(f, product.id)).serviceDurationMin, null);
    await assert.rejects(
      () =>
        prepare(
          "UPDATE products SET product_type='invalid' WHERE id=?",
          product.id,
        ).run(),
      /CHECK/,
    );
    await assert.rejects(
      () =>
        prepare(
          "UPDATE products SET service_duration_min=-1 WHERE id=?",
          product.id,
        ).run(),
      /CHECK/,
    );
  });
}
