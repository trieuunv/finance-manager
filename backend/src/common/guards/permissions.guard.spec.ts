import { ExecutionContext, ForbiddenException } from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { UserRole } from '@prisma/client';
import { AdminController } from '../../admin/admin.controller';
import {
  Permission,
  PERMISSIONS_KEY,
  permissionsFor,
  RequirePermissions,
} from '../security/permissions';
import { PermissionsGuard } from './permissions.guard';

jest.mock('../../auth/guards/jwt-auth.guard', () => ({
  JwtAuthGuard: class {},
}));

class Fixture {
  @RequirePermissions(Permission.RolesManage) role(this: void) {}
  @RequirePermissions(Permission.UsersRead, Permission.CategoriesRead) read(
    this: void,
  ) {}
  unprotected(this: void) {}
}

describe('PermissionsGuard and administrative route coverage', () => {
  const reflector = new Reflector();
  const guard = new PermissionsGuard(reflector);
  const context = (role: UserRole, name: keyof Fixture) =>
    ({
      switchToHttp: () => ({ getRequest: () => ({ user: { role } }) }),
      getHandler: () => Fixture.prototype[name],
      getClass: () => Fixture,
    }) as unknown as ExecutionContext;

  it('restricts role changes to SUPER_ADMIN and requires every declared permission', () => {
    expect(() => guard.canActivate(context('ADMIN', 'role'))).toThrow(
      ForbiddenException,
    );
    expect(guard.canActivate(context('SUPER_ADMIN', 'role'))).toBe(true);
    expect(guard.canActivate(context('ADMIN', 'read'))).toBe(true);
    expect(() => guard.canActivate(context('USER', 'read'))).toThrow(
      ForbiddenException,
    );
    expect(permissionsFor('USER')).toEqual([]);
  });
  it('fails closed when no permissions are declared', () => {
    expect(() =>
      guard.canActivate(context('SUPER_ADMIN', 'unprotected')),
    ).toThrow(ForbiddenException);
  });
  it('declares explicit permissions on every administrative handler', () => {
    for (const name of Object.getOwnPropertyNames(
      AdminController.prototype,
    ).filter((name) => name !== 'constructor')) {
      const handler = Object.getOwnPropertyDescriptor(
        AdminController.prototype,
        name,
      )?.value as (...args: unknown[]) => unknown;
      expect(
        reflector.get<Permission[]>(PERMISSIONS_KEY, handler),
      ).not.toHaveLength(0);
      expect(
        reflector.get<Permission[]>(PERMISSIONS_KEY, handler),
      ).toBeDefined();
    }
  });
});
