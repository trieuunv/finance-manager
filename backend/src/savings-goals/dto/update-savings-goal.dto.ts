import { Transform } from 'class-transformer';
import {
  IsDateString,
  IsEnum,
  IsNotEmpty,
  IsNumber,
  IsOptional,
  IsString,
  Max,
  MaxLength,
  Min,
  ValidateIf,
} from 'class-validator';
import { GoalStatus } from '@prisma/client';

export class UpdateSavingsGoalDto {
  @Transform(({ value }) => (typeof value === 'string' ? value.trim() : value))
  @IsString()
  @IsNotEmpty()
  @MaxLength(100)
  @ValidateIf((_, value) => value !== undefined)
  name?: string;

  @IsNumber({ maxDecimalPlaces: 2 })
  @Min(0.01)
  @Max(999999999999)
  @ValidateIf((_, value) => value !== undefined)
  targetAmount?: number;

  @IsDateString()
  @IsOptional()
  targetDate?: string | null;

  @IsEnum(GoalStatus)
  @ValidateIf((_, value) => value !== undefined)
  status?: GoalStatus;
}
