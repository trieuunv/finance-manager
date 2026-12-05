import { Type } from 'class-transformer';
import { IsDateString, IsNumber, IsOptional, IsString, Length, Min } from 'class-validator';

export class ConvertQueryDto {
  @Type(() => Number)
  @IsNumber()
  @Min(0)
  amount: number;

  @IsString()
  @Length(3, 3)
  from: string;

  @IsString()
  @Length(3, 3)
  to: string;

  @IsDateString()
  @IsOptional()
  date?: string;
}
