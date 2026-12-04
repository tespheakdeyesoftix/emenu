type ListExportPage<Row> = {
  rows: Row[];
  page: number;
  total: number;
  hasMore: boolean;
};

export async function collectListExportRows<Row extends { id: string }>(
  fetchPage: (page: number) => Promise<ListExportPage<Row>>,
  signal: AbortSignal,
  progress: (count: number) => void,
  changedCode: string,
  expectedTotal?: number,
): Promise<Row[]> {
  const rows: Row[] = [];
  const ids = new Set<string>();
  for (let page = 1; ; page++) {
    signal.throwIfAborted();
    const result = await fetchPage(page);
    signal.throwIfAborted();
    expectedTotal ??= result.total;
    if (
      result.page !== page ||
      result.total !== expectedTotal ||
      (!result.rows.length && result.hasMore)
    )
      throw new Error(changedCode);
    for (const row of result.rows) {
      if (ids.has(row.id)) throw new Error(changedCode);
      ids.add(row.id);
      rows.push(row);
    }
    progress(rows.length);
    if (!result.hasMore) {
      if (rows.length !== expectedTotal) throw new Error(changedCode);
      return rows;
    }
  }
}
