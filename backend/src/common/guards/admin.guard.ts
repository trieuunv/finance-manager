import {
  CanActivate,
  ExecutionContext,
  ForbiddenException,
  Injectable,
} from '@nestjs/common';
import { UserRole, UserStatus } from '@prisma/client';
import { AuthUser } from '../decorators/current-user.decorator';

/** Identity is loaded from the database by JwtStrategy, never from client role claims. */
@Injectable()
export class AdminGuard implements CanActivate {
  canActivate(context: ExecutionContext): boolean {
    const user: AuthUser | undefined = context
      .switchToHttp()
      .getRequest<{ user?: AuthUser }>().user;
    if (
      !user ||
      !user.emailVerified ||
      user.status !== UserStatus.ACTIVE ||
      (user.role !== UserRole.ADMIN && user.role !== UserRole.SUPER_ADMIN)
    ) {
      throw new ForbiddenException(
        'Cần tài khoản quản trị đang hoạt động và đã xác minh email',
      );
    }
    return true;
  }
}
