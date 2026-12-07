import { SetMetadata } from '@nestjs/common';
import { UserRole } from '@prisma/client';

export enum Permission {
  RequestsRead = 'requests:read',
  RequestsManage = 'requests:manage',
  OverviewRead = 'overview:read',
  MonitoringRead = 'monitoring:read',
  UsersRead = 'users:read',
  UsersManage = 'users:manage',
  RolesManage = 'roles:manage',
  CategoriesRead = 'categories:read',
  CategoriesManage = 'categories:manage',
  RatesManage = 'rates:manage',
  AuditRead = 'audit:read',
}

const adminPermissions = [
  Permission.RequestsRead,
  Permission.RequestsManage,
  Permission.OverviewRead,
  Permission.MonitoringRead,
  Permission.UsersRead,
  Permission.UsersManage,
  Permission.CategoriesRead,
  Permission.CategoriesManage,
  Permission.RatesManage,
  Permission.AuditRead,
];
const rolePermissions: Record<UserRole, readonly Permission[]> = {
  USER: [],
  ADMIN: adminPermissions,
  SUPER_ADMIN: [...adminPermissions, Permission.RolesManage],
};

export function permissionsFor(role: UserRole): readonly Permission[] {
  return Object.hasOwn(rolePermissions, role) ? rolePermissions[role] : [];
}
export const PERMISSIONS_KEY = 'admin:permissions';
export const RequirePermissions = (...permissions: Permission[]) =>
  SetMetadata(PERMISSIONS_KEY, permissions);
