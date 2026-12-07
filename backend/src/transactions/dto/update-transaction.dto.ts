import { ArrayMaxSize, ArrayUnique, IsArray, IsDateString, IsNumber, IsOptional, IsString, IsUUID, Min } from 'class-validator';

export class UpdateTransactionDto {
  @IsString()
  @IsOptional()
  walletId?: string;

  @IsString()
  @IsOptional()
  destinationWalletId?: string;

  @IsNumber()
  @Min(0)
  @IsOptional()
  transferFee?: number;

  @IsString()
  @IsOptional()
  categoryId?: string;

  @IsNumber()
  @IsOptional()
  @Min(0.01)
  amount?: number;

  @IsString()
  @IsOptional()
  type?: string;

  @IsDateString()
  @IsOptional()
  transactionDate?: string;

  @IsString()
  @IsOptional()
  note?: string;

  @IsArray()
  @ArrayUnique()
  @ArrayMaxSize(20)
  @IsUUID('4', { each: true })
  @IsOptional()
  tagIds?: string[];
}
