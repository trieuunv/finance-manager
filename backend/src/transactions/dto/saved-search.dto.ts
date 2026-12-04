import { Transform, Type } from 'class-transformer';
import {
  IsDefined,
  IsObject,
  IsString,
  Length,
  ValidateNested,
} from 'class-validator';
import { TransactionFiltersDto } from './transaction-query.dto';

export class SaveSearchDto {
  @Transform(({ value }: { value: unknown }) =>
    typeof value === 'string' ? value.trim() : value,
  )
  @IsString()
  @Length(1, 80)
  name: string;

  @IsDefined()
  @IsObject()
  @ValidateNested()
  @Type(() => TransactionFiltersDto)
  filters: TransactionFiltersDto;
}
