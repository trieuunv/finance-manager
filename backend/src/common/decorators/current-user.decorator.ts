import { createParamDecorator, ExecutionContext } from '@nestjs/common';
import { UserRole, UserStatus } from '@prisma/client';

export interface AuthUser {
  id: string;
  role: UserRole;
  status: UserStatus;
  sessionId: string;
  email: string;
  emailVerified?: boolean;
  fullName: string;
  baseCurrency: string;
  createdAt: Date;
}

export const CurrentUser = createParamDecorator(
  (field: keyof AuthUser | undefined, ctx: ExecutionContext) => {
    const user: AuthUser = ctx.switchToHttp().getRequest().user;
    return field ? user?.[field] : user;
  },
);
