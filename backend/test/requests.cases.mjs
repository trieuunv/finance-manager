import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';

export async function verifyRequests({
  call,
  ok,
  register,
  database,
  ordinary,
  admin,
  superAdmin,
  password,
}) {
  const payload = (type = 'SUPPORT') => ({
    clientRequestId: randomUUID(),
    type,
    subject: `Request ${type}`,
    description: 'Private request description fixture',
  });
  const input = payload();
  assert.equal((await call('requests', null, input)).status, 401);
  for (const [path, body, method] of [
    ['admin/requests'],
    ['admin/requests/missing'],
    [
      'admin/requests/missing',
      { expectedVersion: 1, status: 'IN_PROGRESS', reason: 'Triage request' },
      'PATCH',
    ],
  ]) {
    assert.equal((await call(path, null, body, method)).status, 401);
    assert.equal((await call(path, ordinary, body, method)).status, 403);
  }
  for (const body of [
    { ...input, userId: admin.user.id },
    { ...input, status: 'RESOLVED' },
    { ...input, type: 'OTHER' },
    { ...input, clientRequestId: 'not-uuid' },
    { ...input, description: 'short' },
    { ...input, subject: 'x'.repeat(151) },
    { ...input, description: 'x'.repeat(5001) },
  ])
    assert.equal((await call('requests', ordinary, body)).status, 400);
  const duplicates = await Promise.all([
    ok('requests', ordinary, input),
    ok('requests', ordinary, input),
  ]);
  const request = duplicates[0].data;
  assert.equal(request.id, duplicates[1].data.id);
  assert.equal(request.userId, ordinary.user.id);
  assert.equal(request.version, 1);
  assert.equal(
    (
      await call('requests', ordinary, {
        ...input,
        subject: 'Different subject',
      })
    ).status,
    409,
  );
  assert.equal((await call(`requests/${request.id}`, admin)).status, 404);
  const requestPath = `admin/requests/${request.id}`;
  assert.equal((await call(requestPath, admin)).cacheControl, 'no-store');
  assert.equal(
    (await call(`requests/${request.id}`, ordinary)).cacheControl,
    'no-store',
  );
  assert.equal((await call('requests', ordinary)).cacheControl, 'no-store');
  assert.equal((await call('admin/requests', admin)).cacheControl, 'no-store');
  for (const query of [
    'page=0',
    'limit=101',
    'type=OTHER',
    'status=DELETED',
    'assignment=someone',
    'userId=someone',
  ])
    assert.equal((await call(`admin/requests?${query}`, admin)).status, 400);
  const list = await ok('requests', ordinary);
  assert.ok(list.data.every((row) => row.userId === ordinary.user.id));
  assert.ok(!('description' in list.data[0]));
  assert.ok(!('clientRequestId' in request));
  for (const body of [
    { status: 'RESOLVED', reason: 'Review request' },
    { status: 'DELETED', reason: 'Review request', expectedVersion: 1 },
    { status: 'IN_PROGRESS', reason: 'Review request', expectedVersion: null },
    {
      status: 'IN_PROGRESS',
      reason: 'Review request',
      expectedVersion: 1,
      response: null,
    },
    {
      status: 'IN_PROGRESS',
      reason: 'Review request',
      expectedVersion: 1,
      assignedToId: 'forged',
    },
  ])
    assert.equal((await call(requestPath, admin, body, 'PATCH')).status, 400);
  assert.equal(
    (
      await call(
        requestPath,
        admin,
        { status: 'RESOLVED', expectedVersion: 1, reason: 'Review request' },
        'PATCH',
      )
    ).status,
    400,
  );
  const progress = (
    await ok(
      requestPath,
      admin,
      {
        status: 'IN_PROGRESS',
        takeOwnership: true,
        expectedVersion: 1,
        reason: 'Triage request',
        response: 'Private response fixture',
      },
      'PATCH',
    )
  ).data;
  assert.equal(progress.assignedToId, admin.user.id);
  assert.equal(progress.version, 2);
  assert.equal(
    (await ok(`requests/${request.id}`, ordinary)).data.response,
    'Private response fixture',
  );
  const staleAuditCount = await database.adminAuditLog.count({
    where: { targetId: request.id },
  });
  assert.equal(
    (
      await call(
        requestPath,
        superAdmin,
        {
          status: 'REJECTED',
          expectedVersion: 1,
          response: 'Old operator response',
          reason: 'Stale request',
        },
        'PATCH',
      )
    ).status,
    409,
  );
  assert.equal(
    await database.adminAuditLog.count({ where: { targetId: request.id } }),
    staleAuditCount,
  );
  assert.equal(
    (await ok('admin/requests?assignment=mine', admin)).data[0].id,
    request.id,
  );
  assert.equal(
    (await ok('admin/requests?assignment=unassigned', admin)).meta.total,
    0,
  );

  // An audit storage failure must roll back both the response and version.
  await database.$executeRawUnsafe(
    `ALTER TABLE admin_audit_logs ADD CONSTRAINT request_audit_failure CHECK (reason <> 'request rollback')`,
  );
  try {
    assert.equal(
      (
        await call(
          requestPath,
          admin,
          {
            status: 'RESOLVED',
            expectedVersion: 2,
            response: 'Rollback response',
            reason: 'request rollback',
          },
          'PATCH',
        )
      ).status,
      500,
    );
    assert.equal((await ok(requestPath, admin)).data.version, 2);
    assert.equal(
      (await ok(requestPath, admin)).data.response,
      'Private response fixture',
    );
  } finally {
    await database.$executeRawUnsafe(
      'ALTER TABLE admin_audit_logs DROP CONSTRAINT request_audit_failure',
    );
  }
  const competing = await Promise.all(
    [admin, superAdmin].map((session) =>
      call(
        requestPath,
        session,
        {
          status: 'RESOLVED',
          expectedVersion: 2,
          response: 'Completed handling fixture',
          reason: 'Complete request',
        },
        'PATCH',
      ),
    ),
  );
  assert.deepEqual(competing.map((row) => row.status).sort(), [200, 409]);
  const closed = (await ok(requestPath, admin)).data;
  assert.ok(closed.closedAt);
  assert.equal(
    (
      await call(
        requestPath,
        admin,
        {
          status: 'REJECTED',
          expectedVersion: closed.version,
          response: 'Change closure',
          reason: 'Try changing closure',
        },
        'PATCH',
      )
    ).status,
    400,
  );
  const reopened = (
    await ok(
      requestPath,
      superAdmin,
      {
        status: 'IN_PROGRESS',
        expectedVersion: closed.version,
        takeOwnership: true,
        reason: 'Reopen request',
      },
      'PATCH',
    )
  ).data;
  assert.equal(reopened.closedAt, null);
  assert.equal(reopened.assignedToId, superAdmin.user.id);
  const events = (
    await ok(
      `admin/audit-logs?targetType=SERVICE_REQUEST&targetId=${request.id}`,
      admin,
    )
  ).data;
  assert.ok(events.length >= 3);
  const serialized = JSON.stringify(events);
  for (const privateValue of [
    'Private response fixture',
    input.description,
    input.subject,
    ordinary.user.email,
  ])
    assert.ok(!serialized.includes(privateValue));

  const privateUser = await register('request-data-user');
  await database.user.update({
    where: { id: privateUser.user.id },
    data: { emailVerified: false },
  });
  assert.equal(
    (await call('requests', privateUser, payload('DATA_EXPORT'))).status,
    400,
  );
  await ok('requests', privateUser, payload());
  await database.user.update({
    where: { id: privateUser.user.id },
    data: { emailVerified: true },
  });
  const exportRequest = (
    await ok('requests', privateUser, payload('DATA_EXPORT'))
  ).data;
  await ok('requests', privateUser, payload('ACCOUNT_DELETION'));
  assert.equal(
    (await call(`requests/${exportRequest.id}`, ordinary)).status,
    404,
  );
  for (let i = 0; i < 7; i++) await ok('requests', privateUser, payload());
  assert.equal((await call('requests', privateUser, payload())).status, 400);
  const page1 = await ok(
    `admin/requests?search=${privateUser.user.id}&limit=3`,
    admin,
  );
  const page2 = await ok(
    `admin/requests?search=${privateUser.user.id}&limit=3&page=2`,
    superAdmin,
  );
  assert.equal(page1.meta.total, 10);
  assert.equal(page1.meta.totalPages, 4);
  assert.ok(page1.data.every((a) => !page2.data.some((b) => b.id === a.id)));
  assert.equal(
    (
      await ok(
        `admin/requests?search=${privateUser.user.id}&type=DATA_EXPORT`,
        admin,
      )
    ).meta.total,
    1,
  );
  assert.ok(
    await database.user.findUnique({ where: { id: privateUser.user.id } }),
  );
  await ok(
    'data/account',
    privateUser,
    { confirmEmail: privateUser.user.email, currentPassword: password },
    'DELETE',
  );
  assert.equal(
    await database.serviceRequest.count({
      where: { userId: privateUser.user.id },
    }),
    0,
  );
  assert.equal(
    (await call(`admin/requests/${exportRequest.id}`, admin)).status,
    404,
  );
}
