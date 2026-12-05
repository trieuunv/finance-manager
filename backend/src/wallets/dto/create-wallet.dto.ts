import { IsBoolean, IsIn, IsNotEmpty, IsNumber, IsOptional, IsString } from 'class-validator';
import { SUPPORTED_CURRENCIES } from '../../common/utils/currencies';

export class CreateWalletDto {
  @IsString()
  @IsNotEmpty()
  name: string;

  @IsString()
  @IsOptional()
  type?: string; // CASH, BANK, E_WALLET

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
