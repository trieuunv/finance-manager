import assert from 'node:assert/strict';

export async function verifyAdminAudit({
  database,
  call,
  admin,
  superAdmin,
  ordinary,
}) {
  const targetId = 'audit-history-fixture';
  const events = [
    ['audit-before', '2020-01-01T23:59:59.999Z', 'ADMIN'],
    ['audit-start', '2020-01-02T00:00:00.000Z', 'ADMIN'],
    ['audit-end-a', '2020-01-02T23:59:59.999Z', 'SUPER_ADMIN'],
    ['audit-end-b', '2020-01-02T23:59:59.999Z', 'SUPER_ADMIN'],
    ['audit-after', '2020-01-03T00:00:00.000Z', 'ADMIN'],
  ].map(([id, date, actorRole]) => ({
    id,
    createdAt: new Date(date),
    actorRole,
    actorId: actorRole === 'ADMIN' ? admin.user.id : superAdmin.user.id,
    targetType: 'CATEGORY',
    targetId,
    action: 'SYSTEM_CATEGORY_UPDATED',
    reason: 'Review category configuration',
    before: { isArchived: false },
    after: { isArchived: true },
  }));
  await database.adminAuditLog.createMany({ data: events });
  const path = `admin/audit-logs?targetType=CATEGORY&targetId=${targetId}&startDate=2020-01-02&endDate=2020-01-02`;
  for (const actor of [admin, superAdmin]) {
    const result = await call(`${path}&limit=2`, actor);
    assert.equal(result.status, 200);
    assert.equal(result.data.meta.total, 3);
    assert.deepEqual(
      result.data.data.map((row) => row.id),
      ['audit-end-b', 'audit-end-a'],
    );
    assert.match(result.cacheControl, /no-store/);
    const next = await call(`${path}&limit=2&page=2`, actor);
    assert.deepEqual(
      next.data.data.map((row) => row.id),
      ['audit-start'],
    );
    const ascending = await call(`${path}&sort=oldest`, actor);
    assert.deepEqual(
      ascending.data.data.map((row) => row.id),
      ['audit-start', 'audit-end-a', 'audit-end-b'],
    );
    const filtered = await call(
      `${path}&actorRole=ADMIN&actorId=${admin.user.id}&action=SYSTEM_CATEGORY_UPDATED`,
      actor,
    );
    assert.deepEqual(
      filtered.data.data.map((row) => row.id),
      ['audit-start'],
    );
    const empty = await call(`${path}&action=USER_ROLE_CHANGED`, actor);
    assert.equal(empty.data.meta.total, 0);
    assert.deepEqual(empty.data.data, []);
  }
  for (const query of [
    'action=UNKNOWN',
    'actorRole=USER',
    'startDate=2026-02-30',
    'sort=invalid',
    'startDate=2020-01-03&endDate=2020-01-01',
    'limit=101',
  ]) {
    assert.equal(
      (await call(`admin/audit-logs?${query}`, superAdmin)).status,
      400,
    );
  }
  assert.equal((await call(path, ordinary)).status, 403);
  assert.equal((await call(path)).status, 401);
  for (const method of ['PATCH', 'DELETE']) {
    assert.equal(
      (await call('admin/audit-logs/audit-start', superAdmin, {}, method))
        .status,
      404,
    );
  }
  await assert.rejects(
    database.adminAuditLog.update({
      where: { id: 'audit-start' },
      data: { reason: 'rewrite' },
    }),
  );
  await assert.rejects(
    database.adminAuditLog.delete({ where: { id: 'audit-start' } }),
  );
  await assert.rejects(
    database.$executeRawUnsafe('TRUNCATE TABLE admin_audit_logs'),
  );
  assert.equal(
    (await database.adminAuditLog.findUnique({ where: { id: 'audit-start' } }))
      .reason,
    'Review category configuration',
  );
}
