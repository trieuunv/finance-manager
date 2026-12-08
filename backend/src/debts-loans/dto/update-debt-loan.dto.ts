import { Transform } from 'class-transformer';
import {
  IsDateString,
  IsEnum,
  IsNotEmpty,
  IsNumber,
  IsString,
  Max,
  MaxLength,
  Min,
  ValidateIf,
} from 'class-validator';
import { DebtStatus } from '@prisma/client';

// Principal, direction and currency are immutable. Payments alone reduce the balance.
export class UpdateDebtLoanDto {
  @ValidateIf((_, value) => value !== undefined)
  @Transform(({ value }) => (typeof value === 'string' ? value.trim() : value))
  @IsString()
  @IsNotEmpty()
  @MaxLength(100)
  personName?: string;

  @ValidateIf((_, value) => value !== undefined && value !== null)
  @IsDateString()
  dueDate?: string | null;

  @ValidateIf((_, value) => value !== undefined)
  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0)
  @Max(999.99)
  interestRate?: number;

  @ValidateIf((_, value) => value !== undefined)
  @IsEnum(DebtStatus)
  status?: DebtStatus;
}
