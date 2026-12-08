import {
  IsNotEmpty,
  IsNumber,
  IsOptional,
  IsString,
  IsUUID,
  Max,
  MaxLength,
  Min,
} from 'class-validator';

export class DepositSavingsGoalDto {
  @IsString()
  @IsNotEmpty()
  walletId: string;

  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0.01)
  @Max(999999999999)
  amount: number;

  @IsUUID('4')
  requestId: string;

  @IsString()
  @IsOptional()
  @MaxLength(500)
  note?: string;
}
