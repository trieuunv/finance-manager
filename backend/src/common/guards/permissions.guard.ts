import {
  CanActivate,
  ExecutionContext,
  ForbiddenException,
  Injectable,
} from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import { AuthUser } from '../decorators/current-user.decorator';
import {
  Permission,
  PERMISSIONS_KEY,
  permissionsFor,
} from '../security/permissions';

@Injectable()
export class PermissionsGuard implements CanActivate {
  constructor(private readonly reflector: Reflector) {}

  canActivate(context: ExecutionContext) {
    const required = this.reflector.getAllAndOverride<Permission[]>(
      PERMISSIONS_KEY,
      [context.getHandler(), context.getClass()],
    );
    const user = context.switchToHttp().getRequest<{ user?: AuthUser }>().user;
    if (
      !user ||
      !required?.length ||
      !required.every((permission) =>
        permissionsFor(user.role).includes(permission),
      )
    ) {
      throw new ForbiddenException(
        'Không có quyền thực hiện thao tác quản trị này',
      );
    }
    return true;
  }
}
