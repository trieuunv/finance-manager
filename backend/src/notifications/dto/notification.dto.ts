import { ArrayMaxSize, IsArray, IsBoolean, IsDateString, IsIn, IsInt, IsNumber, IsOptional, IsString, IsUUID, Length, Matches, Max, MaxLength, Min, ValidateIf } from 'class-validator';

export class NotificationSettingsDto {
  @IsInt() @Min(0) revision: number;
  @IsOptional() @IsBoolean() enabled?: boolean;
  @IsOptional() @IsString() @Length(1, 100) timeZone?: string;
  @IsOptional() @IsBoolean() followDeviceTimeZone?: boolean;
  @IsOptional() @IsBoolean() quietEnabled?: boolean;
  @IsOptional() @IsInt() @Min(0) @Max(1439) quietStart?: number;
  @IsOptional() @IsInt() @Min(0) @Max(1439) quietEnd?: number;
  @IsOptional() @IsBoolean() entryEnabled?: boolean;
  @IsOptional() @IsInt() @Min(0) @Max(1439) entryMinute?: number;
  @IsOptional() @IsBoolean() billsEnabled?: boolean;
  @IsOptional() @IsBoolean() debtsEnabled?: boolean;
  @IsOptional() @IsBoolean() recurringEnabled?: boolean;
  @IsOptional() @IsBoolean() budgetEnabled?: boolean;
}

export class CreateReminderDto {
  @IsUUID() id: string;
  @IsString() @Length(1, 100) title: string;
  @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) startDate: string;
  @IsInt() @Min(0) @Max(1439) minute: number;
  @IsIn(['ONCE', 'DAILY', 'WEEKLY', 'MONTHLY', 'YEARLY']) frequency: 'ONCE' | 'DAILY' | 'WEEKLY' | 'MONTHLY' | 'YEARLY';
  @IsOptional() @IsNumber({ maxDecimalPlaces: 2 }) @Min(0) @Max(9999999999999) amount?: number;
  @IsOptional() @IsIn(['VND', 'USD']) currency?: string;
}
export class UpdateReminderDto {
  @IsInt() @Min(0) revision: number;
  @IsOptional() @IsString() @Length(1, 100) title?: string;
  @IsOptional() @IsDateString({ strict: true }) @Matches(/^\d{4}-\d{2}-\d{2}$/) startDate?: string;
  @IsOptional() @IsInt() @Min(0) @Max(1439) minute?: number;
  @IsOptional() @IsIn(['ONCE', 'DAILY', 'WEEKLY', 'MONTHLY', 'YEARLY']) frequency?: 'ONCE' | 'DAILY' | 'WEEKLY' | 'MONTHLY' | 'YEARLY';
  @IsOptional() @IsBoolean() enabled?: boolean;
  @ValidateIf((_, value) => value !== undefined && value !== null) @IsNumber({ maxDecimalPlaces: 2 }) @Min(0) @Max(9999999999999) amount?: number | null;
  @IsOptional() @IsIn(['VND', 'USD']) currency?: string;
}

export class NotificationDeviceDto {
  @IsUUID() installationId: string;
  @IsIn(['android', 'ios', 'macos', 'windows', 'linux', 'web']) platform: string;
  @IsIn(['granted', 'provisional', 'denied', 'notDetermined', 'unsupported']) permission: string;
  @IsOptional() @IsString() @Length(10, 4096) token?: string;
}
export class LocalCoverageDto {
  @IsUUID() installationId: string;
  @IsInt() @Min(0) revision: number;
  @IsArray() @ArrayMaxSize(48) @MaxLength(64, { each: true }) @IsString({ each: true }) eventKeys: string[];
}
export class OpenNotificationDto {
  @IsString() @Length(64, 64) eventKey: string;
}
export class DisplayNotificationDto extends OpenNotificationDto {
  @IsUUID() installationId: string;
}
