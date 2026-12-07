import { ArrayMaxSize, ArrayUnique, IsArray, IsDateString, IsNumber, IsOptional, IsString, IsUUID, Min } from 'class-validator';

export class TransferWalletDto {
  @IsString()
  @IsOptional()
  fromWalletId?: string;

  @IsString()
  @IsOptional()
  sourceWalletId?: string;

  @IsString()
  @IsOptional()
  toWalletId?: string;

  @IsString()
  @IsOptional()
  destinationWalletId?: string;

  @IsNumber()
  @Min(0.01)
  amount: number;

  @IsNumber()
  @IsOptional()
  @Min(0)
  transferFee?: number;

  @IsUUID()
  requestId: string;

  @IsDateString()
  @IsOptional()
  transferDate?: string;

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
