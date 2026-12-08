import { Transform } from 'class-transformer';
import {
  IsBoolean,
  IsDateString,
  Matches,
  IsEnum,
  IsIn,
  IsInt,
  IsNotEmpty,
  IsNumber,
  IsString,
  Max,
  MaxLength,
  Min,
  ValidateIf,
} from 'class-validator';
import { FrequencyType } from '@prisma/client';

export class UpdateRecurringTransactionDto {
  @IsInt() @Min(1) version: number;
  @ValidateIf((_, v) => v !== undefined)
  @IsString()
  @IsNotEmpty()
  walletId?: string;
  @ValidateIf((_, v) => v !== undefined)
  @IsString()
  @IsNotEmpty()
  categoryId?: string;
  @ValidateIf((_, v) => v !== undefined)
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0.01)
  @Max(999999999999)
  amount?: number;
  @ValidateIf((_, v) => v !== undefined) @IsIn(['EXPENSE', 'INCOME']) type?:
    'EXPENSE' | 'INCOME';
  @ValidateIf((_, v) => v !== undefined)
  @IsEnum(FrequencyType)
  frequency?: FrequencyType;
  @ValidateIf((_, v) => v !== undefined)
  @IsDateString({ strict: true })
  @Matches(/(?:Z|[+-]\d{2}:\d{2})$/)
  startDate?: string;
  @ValidateIf((_, v) => v !== undefined && v !== null)
  @IsDateString({ strict: true })
  @Matches(/(?:Z|[+-]\d{2}:\d{2})$/)
  endDate?: string | null;
  @ValidateIf((_, v) => v !== undefined) @IsBoolean() isActive?: boolean;
  @ValidateIf((_, v) => v !== undefined)
  @IsString()
  @MaxLength(100)
  @IsNotEmpty()
  @Transform(({ value }) => (typeof value === 'string' ? value.trim() : value))
  name?: string;
  @ValidateIf((_, v) => v !== undefined)
  @IsString()
  @MaxLength(500)
  @Transform(({ value }) => (typeof value === 'string' ? value.trim() : value))
  note?: string;
  @ValidateIf((_, v) => v !== undefined)
  @IsString()
  @MaxLength(100)
  timeZone?: string;
}
