import { Transform, Type } from 'class-transformer';
import { UserRole, UserStatus } from '@prisma/client';
import {
  IsBoolean,
  IsDateString,
  IsEnum,
  IsHexColor,
  IsIn,
  IsInt,
  IsISO8601,
  IsOptional,
  IsString,
  Length,
  Max,
  MaxLength,
  Matches,
  Min,
  ValidateIf,
} from 'class-validator';
import { UpsertExchangeRateDto } from '../../exchange-rates/dto/upsert-exchange-rate.dto';

const trim = ({ value }: { value: unknown }) =>
  typeof value === 'string' ? value.trim() : value;

export class PageDto {
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  @Max(1000000)
  page = 1;
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  @Max(100)
  limit = 20;
}
export class UsersQueryDto extends PageDto {
  @IsOptional()
  @Transform(trim)
  @IsString()
  @MaxLength(100)
  search?: string;
  @IsOptional()
  @IsEnum(UserRole)
  role?: UserRole;
  @IsOptional()
  @IsEnum(UserStatus)
  status?: UserStatus;
  @IsOptional()
  @IsIn(['true', 'false'])
  verified?: string;
  @IsOptional()
  @IsIn(['newest', 'oldest', 'name_asc', 'name_desc'])
  sort: 'newest' | 'oldest' | 'name_asc' | 'name_desc' = 'newest';
}
export class OperationsQueryDto {
  @IsOptional()
  @Type(() => Number)
  @IsIn([7, 30, 90])
  days = 7;
}
export class MonitoringQueryDto extends PageDto {
  @IsOptional()
  @Type(() => Number)
  @IsIn([7, 30])
  days = 7;
  @IsOptional()
  @IsIn(['RECURRING', 'NOTIFICATIONS', 'CSV_IMPORT', 'BACKUP_RESTORE'])
  source?: string;
  @IsOptional()
  @IsIn(['RUNNING', 'SUCCEEDED', 'PARTIAL', 'FAILED'])
  status?: string;
  @IsOptional()
  @IsIn(['jobs', 'sync'])
  kind?: string;
  @IsOptional()
  @IsIn(['true', 'false'])
  attention?: string;
}
export class RecurringMonitorQueryDto extends PageDto {
  @IsOptional()
  @IsIn(['due', 'active', 'paused'])
  state?: string;
}
export class AdminRatesQueryDto extends PageDto {
  @IsOptional()
  @Transform(({ value }: { value: unknown }) =>
    typeof value === 'string' ? value.trim().toUpperCase() : value,
  )
  @Matches(/^[A-Z]{3}$/)
  from?: string;
  @IsOptional()
  @Transform(({ value }: { value: unknown }) =>
    typeof value === 'string' ? value.trim().toUpperCase() : value,
  )
  @Matches(/^[A-Z]{3}$/)
  to?: string;
  @IsOptional()
  @Matches(/^\d{4}-\d{2}-\d{2}$/)
  @IsDateString({ strict: true })
  startDate?: string;
  @IsOptional()
  @Matches(/^\d{4}-\d{2}-\d{2}$/)
  @IsDateString({ strict: true })
  endDate?: string;
}
export class UpsertAdminRateDto extends UpsertExchangeRateDto {
  @Transform(trim)
  @IsString()
  @Length(3, 500)
  reason: string;
  @ValidateIf((_, value) => value !== undefined)
  @IsISO8601({ strict: true })
  expectedUpdatedAt?: string;
}
export class SystemCategoriesQueryDto extends PageDto {
  @IsOptional()
  @Transform(trim)
  @IsString()
  @MaxLength(100)
  search?: string;
  @IsOptional()
  @IsIn(['EXPENSE', 'INCOME'])
  type?: 'EXPENSE' | 'INCOME';
  @IsOptional()
  @IsIn(['true', 'false'])
  archived?: string;
  @IsOptional()
  @IsIn(['true', 'false'])
  rootOnly?: string;
}
export class AuditQueryDto extends PageDto {
  @IsOptional()
  @Transform(trim)
  @IsString()
  @Length(1, 100)
  actorId?: string;
  @IsOptional()
  @IsIn(['USER', 'CATEGORY', 'EXCHANGE_RATE', 'SERVICE_REQUEST'])
  targetType?: string;
  @IsOptional()
  @Transform(trim)
  @IsString()
  @Length(1, 100)
  targetId?: string;
  @IsOptional()
  @IsIn([
    'USER_ROLE_CHANGED',
    'USER_STATUS_CHANGED',
    'USER_PROFILE_UPDATED',
    'USER_SESSIONS_REVOKED',
    'SYSTEM_CATEGORY_CREATED',
    'SYSTEM_CATEGORY_UPDATED',
    'EXCHANGE_RATE_UPDATED',
    'SERVICE_REQUEST_UPDATED',
    'SUPER_ADMIN_BOOTSTRAPPED',
  ])
  action?: string;
  @IsOptional()
  @IsIn(['ADMIN', 'SUPER_ADMIN'])
  actorRole?: UserRole;
  @IsOptional()
  @Matches(/^\d{4}-\d{2}-\d{2}$/)
  @IsDateString({ strict: true })
  startDate?: string;
  @IsOptional()
  @Matches(/^\d{4}-\d{2}-\d{2}$/)
  @IsDateString({ strict: true })
  endDate?: string;
  @IsOptional()
  @IsIn(['newest', 'oldest'])
  sort: 'newest' | 'oldest' = 'newest';
}
export class AdminReasonDto {
  @Transform(trim)
  @IsString()
  @Length(3, 500)
  reason: string;
}
export class ChangeRoleDto extends AdminReasonDto {
  @IsEnum(UserRole)
  role: UserRole;
}
export class ChangeStatusDto extends AdminReasonDto {
  @IsEnum(UserStatus)
  status: UserStatus;
  @ValidateIf((_, value) => value !== undefined)
  @IsEnum(UserStatus)
  expectedStatus?: UserStatus;
  @ValidateIf((_, value) => value !== undefined)
  @IsISO8601({ strict: true })
  expectedUpdatedAt?: string;
}
export class UpdateAdminUserDto extends AdminReasonDto {
  @Transform(trim)
  @IsString()
  @Length(1, 100)
  fullName: string;
  @ValidateIf((_, value) => value !== undefined)
  @IsISO8601({ strict: true })
  expectedUpdatedAt?: string;
}
export class CreateSystemCategoryDto extends AdminReasonDto {
  @Transform(trim)
  @IsString()
  @Length(1, 60)
  name: string;
  @IsOptional()
  @IsString()
  @Length(1, 40)
  icon?: string;
  @IsOptional()
  @IsHexColor()
  color?: string;
  @IsIn(['EXPENSE', 'INCOME'])
  type: 'EXPENSE' | 'INCOME';
  @IsOptional()
  @IsString()
  @Length(1, 100)
  parentId?: string;
}
export class UpdateSystemCategoryDto extends AdminReasonDto {
  @ValidateIf((_, value) => value !== undefined)
  @IsISO8601({ strict: true })
  expectedUpdatedAt?: string;
  @ValidateIf((_, value) => value !== undefined)
  @Transform(trim)
  @IsString()
  @Length(1, 60)
  name?: string;
  @ValidateIf((_, value) => value !== undefined)
  @IsString()
  @Length(1, 40)
  icon?: string;
  @ValidateIf((_, value) => value !== undefined)
  @IsHexColor()
  color?: string;
  @ValidateIf((_, value) => value !== undefined)
  @IsBoolean()
  isArchived?: boolean;
}
