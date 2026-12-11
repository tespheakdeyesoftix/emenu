export function managedProductPricesCases({
  test,
  assert,
  prepare,
  fixture,
  request,
  status,
}) {
  const endpoint = "/api/admin/product-prices";
  const get = async (f, query = "") =>
    status(await request(endpoint + query, f.token), 200);
  async function seed(f, count = 65) {
    await prepare(
      `WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<?)
      INSERT INTO products(id,business_id,category_id,name,slug,code,price_cents)
      SELECT ?||i,?,?,printf('Product %04d',i),?||i,printf('CODE%04d',i),i+0.25 FROM n`,
      count,
      f.business + "-p-",
      f.business,
      f.business + "_category",
      "product-",
    ).run();
  }
  test("Managed product prices page products and their prices with tenant-safe server filters", async () => {
    const f = await fixture("managed-prices-pages"),
      other = await fixture("managed-prices-foreign");
    await seed(f);
    const normal = await prepare(
      "SELECT id FROM price_lists WHERE business_id=? AND is_normal=1",
      f.business,
    ).first("id");
    await prepare(
      `INSERT INTO product_prices(business_id,price_list_id,product_id,target_key,price_amount)
      SELECT business_id,?,id,'base',price_cents FROM products WHERE business_id=?`,
      normal,
      f.business,
    ).run();
    const ids = new Set();
    for (let page = 1; page <= 4; page++) {
      const result = await get(f, "?page=" + page);
      assert.equal(result.pageSize, 20);
      assert.equal(result.total, 66);
      assert.equal(result.products.length, page === 4 ? 6 : 20);
      assert.equal(result.hasMore, page < 4);
      assert.equal(result.priceEntries.length, result.products.length);
      for (const product of result.products) {
        assert.ok(!ids.has(product.id));
        ids.add(product.id);
      }
      assert.ok(
        result.priceEntries.every((entry) =>
          result.products.some((product) => product.id === entry.productId),
        ),
      );
    }
    assert.equal(ids.size, 66);
    assert.ok(!ids.has(other.product));
    assert.equal((await get(f, "?page_size=50")).products.length, 50);
    assert.equal((await get(f, "?page_size=100")).products.length, 66);
    assert.deepEqual(
      (await get(f, "?q=CODE0065")).products.map((row) => row.code),
      ["CODE0065"],
    );
    const category = f.business + "-sub";
    await prepare(
      `INSERT INTO categories(id,business_id,name,slug,parent_id) VALUES(?,?,'Child','child',?)`,
      category,
      f.business,
      f.business + "_category",
    ).run();
    await prepare(
      "UPDATE products SET category_id=? WHERE id=?",
      category,
      f.product,
    ).run();
    await prepare(
      "UPDATE products SET deleted_at=CURRENT_TIMESTAMP WHERE id=?",
      f.business + "-p-65",
    ).run();
    await prepare(
      "UPDATE businesses SET menu_cache_version=menu_cache_version+1 WHERE id=?",
      f.business,
    ).run();
    assert.equal(
      (await get(f, "?category_id=" + f.business + "_category")).total,
      65,
    );
    assert.deepEqual(
      (await get(f, "?category_id=" + category)).products.map((row) => row.id),
      [f.product],
    );
    assert.equal(
      (await get(f, "?category_id=" + other.business + "_category")).total,
      0,
    );
    assert.equal((await get(f, "?q=CODE0065")).total, 0);
    assert.equal((await get(f, "?page=99")).page, 4);
    const options = await get(f, "/options");
    assert.ok(options.categories.some((row) => row.id === category));
    assert.ok(
      options.categories.every(
        (row) => row.id !== other.business + "_category",
      ),
    );
    assert.ok(options.priceLists.some((row) => row.id === normal));
    assert.ok(
      options.priceLists.every((row) => row.id !== other.business + "_normal"),
    );
    for (const query of [
      "?page=0",
      "?page=-1",
      "?page=1.5",
      "?page_size=1000",
      "?page_size=garbage",
      "?q=" + "x".repeat(121),
    ])
      await status(await request(endpoint + query, f.token), 400);
    await prepare(
      `UPDATE businesses SET disabled_control_pages_json='["managePrices"]' WHERE id=?`,
      f.business,
    ).run();
    await status(await request(endpoint, f.token), 403);
    await status(await request(endpoint + "/options", f.token), 403);
  });
  test("Managed product prices saves decimal and portion prices, clears overrides and invalidates cached pages", async () => {
    const f = await fixture("managed-prices-save");
    const normal = await prepare(
      "SELECT id FROM price_lists WHERE business_id=? AND is_normal=1",
      f.business,
    ).first("id");
    const special = f.business + "-special",
      archived = f.business + "-archived";
    await prepare(
      `INSERT INTO price_lists(id,business_id,name,is_normal,is_archived) VALUES(?,?,'Special',0,0),(?,?,'Old',0,1)`,
      special,
      f.business,
      archived,
      f.business,
    ).run();
    await prepare(
      `UPDATE products SET portions_json=? WHERE id=?`,
      JSON.stringify([
        { id: "small", labelKm: "Small", priceCents: 1.25 },
        { id: "large", labelKm: "Large", priceCents: 2.5 },
      ]),
      f.product,
    ).run();
    const before = await get(f);
    assert.equal(before.products[0].portions.length, 2);
    const put = async (priceListId, portionId, priceCents) =>
      status(
        await request(endpoint, f.token, "PUT", {
          productId: f.product,
          priceListId,
          portionId,
          priceCents,
        }),
        200,
      );
    await put(normal, "small", 3.75);
    await put(normal, "large", 5.25);
    await put(special, "small", 4.5);
    const after = await get(f);
    assert.equal(
      after.products[0].portions.find((row) => row.id === "small").priceCents,
      3.75,
    );
    assert.equal(
      after.products[0].portions.find((row) => row.id === "large").priceCents,
      5.25,
    );
    assert.equal(
      after.priceEntries.find(
        (row) => row.priceListId === special && row.portionId === "small",
      ).priceCents,
      4.5,
    );
    await put(special, "small", null);
    assert.ok(
      !(await get(f)).priceEntries.some((row) => row.priceListId === special),
    );
    assert.ok(
      !(await get(f, "/options")).priceLists.some((row) => row.id === archived),
    );
    await status(
      await request(endpoint, f.token, "PUT", {
        productId: f.product,
        priceListId: normal,
        portionId: "small",
        priceCents: null,
      }),
      400,
    );
  });
  test("Managed product prices uses cached counts and indexed pages to reduce D1 rows read", async (t) => {
    const f = await fixture("managed-prices-reads");
    await seed(f, 1000);
    const measure = async (query) => {
      const response = await request(
        endpoint + query,
        f.token,
        "GET",
        undefined,
        undefined,
        { "x-test-d1-reads": "1" },
      );
      assert.ok(response.headers.has("x-test-rows-read"));
      return {
        body: await status(response, 200),
        rows: Number(response.headers.get("x-test-rows-read")),
        statements: Number(response.headers.get("x-test-statements")),
      };
    };
    const cold = await measure(""),
      warm = await measure(""),
      next = await measure("?page=2");
    assert.equal(cold.body.products.length, 20);
    assert.equal(next.body.products.length, 20);
    assert.ok(warm.rows < cold.rows, JSON.stringify({ cold, warm }));
    assert.ok(
      next.rows < cold.rows / 3,
      JSON.stringify({ cold: cold.rows, next: next.rows }),
    );
    assert.ok(
      warm.statements < next.statements && next.statements < cold.statements,
    );
    const plan = await prepare(
      `EXPLAIN QUERY PLAN SELECT id FROM products WHERE business_id=? AND deleted_at IS NULL
      ORDER BY COALESCE(NULLIF(name_km,''),name) COLLATE NOCASE,id LIMIT 20 OFFSET 20`,
      f.business,
    ).all();
    assert.ok(
      plan.results.some((row) =>
        row.detail.includes("idx_products_visible_price_order"),
      ),
    );
    assert.ok(!plan.results.some((row) => row.detail.includes("TEMP B-TREE")));
    t.diagnostic(
      `D1 rows: first page ${cold.rows}, cached reopen ${warm.rows}, next page ${next.rows}; statements ${cold.statements}/${warm.statements}/${next.statements}`,
    );
  });
}
