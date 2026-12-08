import { Transform } from 'class-transformer';
import {
  IsDateString,
  Matches,
  IsEnum,
  IsIn,
  IsNotEmpty,
  IsNumber,
  IsString,
  IsUUID,
  Max,
  MaxLength,
  Min,
  ValidateIf,
} from 'class-validator';
import { FrequencyType } from '@prisma/client';

export class CreateRecurringTransactionDto {
  @IsString() @IsNotEmpty() walletId: string;
  @IsString() @IsNotEmpty() categoryId: string;
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0.01)
  @Max(999999999999)
  amount: number;
  @IsIn(['EXPENSE', 'INCOME']) type: 'EXPENSE' | 'INCOME';
  @ValidateIf((_, v) => v !== undefined)
  @IsEnum(FrequencyType)
  frequency?: FrequencyType;
  @IsDateString({ strict: true })
  @Matches(/(?:Z|[+-]\d{2}:\d{2})$/)
  startDate: string;
  @ValidateIf((_, v) => v !== undefined && v !== null)
  @IsDateString({ strict: true })
  @Matches(/(?:Z|[+-]\d{2}:\d{2})$/)
  endDate?: string | null;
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
  @IsUUID('4') requestId: string;
}
