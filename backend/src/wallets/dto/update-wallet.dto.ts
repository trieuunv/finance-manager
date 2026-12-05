import { IsBoolean, IsIn, IsNumber, IsOptional, IsString } from 'class-validator';
import { SUPPORTED_CURRENCIES } from '../../common/utils/currencies';

export class UpdateWalletDto {
  @IsString()
  @IsOptional()
  name?: string;

  @IsString()
  @IsOptional()
  type?: string;

  @IsNumber()
  @IsOptional()
  balance?: number;

  @IsIn(SUPPORTED_CURRENCIES)
  @IsOptional()
  currency?: string;

  @IsBoolean()
  @IsOptional()
  isExcludedFromTotal?: boolean;
}
