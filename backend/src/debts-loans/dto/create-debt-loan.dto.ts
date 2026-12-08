import { Transform } from 'class-transformer';
import {
  IsDateString,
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
import { DebtType } from '@prisma/client';
import { SUPPORTED_CURRENCIES } from '../../common/utils/currencies';

export class CreateDebtLoanDto {
  @Transform(({ value }) => (typeof value === 'string' ? value.trim() : value))
  @IsString()
  @IsNotEmpty()
  @MaxLength(100)
  personName: string;

  @IsEnum(DebtType)
  type: DebtType;

  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0.01)
  @Max(999999999999)
  totalAmount: number;

  @ValidateIf((_, value) => value !== undefined)
  @IsIn(SUPPORTED_CURRENCIES)
  currency?: string;

  @ValidateIf((_, value) => value !== undefined && value !== null)
  @IsDateString()
  dueDate?: string | null;

  @ValidateIf((_, value) => value !== undefined)
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0)
  @Max(999.99)
  interestRate?: number;

  @ValidateIf((_, value) => value !== undefined)
  @IsString()
  @IsNotEmpty()
  walletId?: string;

  @IsUUID('4')
  requestId: string;
}
