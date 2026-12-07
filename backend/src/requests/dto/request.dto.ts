import { Transform } from 'class-transformer';
import {
  IsBoolean,
  IsIn,
  IsInt,
  IsOptional,
  IsString,
  IsUUID,
  Length,
  Min,
  ValidateIf,
} from 'class-validator';
import { PageDto, AdminReasonDto } from '../../admin/dto/admin.dto';

const trim = ({ value }: { value: unknown }) =>
  typeof value === 'string' ? value.trim() : value;
export class CreateRequestDto {
  @IsUUID('4')
  clientRequestId: string;
  @IsIn(['SUPPORT', 'DATA_EXPORT', 'ACCOUNT_DELETION'])
  type: string;
  @Transform(trim)
  @IsString()
  @Length(3, 150)
  subject: string;
  @Transform(trim)
  @IsString()
  @Length(10, 5000)
  description: string;
}
export class RequestsQueryDto extends PageDto {
  @IsOptional()
  @IsIn(['SUPPORT', 'DATA_EXPORT', 'ACCOUNT_DELETION'])
  type?: string;
  @IsOptional()
  @IsIn(['OPEN', 'IN_PROGRESS', 'RESOLVED', 'REJECTED'])
  status?: string;
  @IsOptional()
  @IsIn(['mine', 'unassigned'])
  assignment?: string;
  @IsOptional()
  @Transform(trim)
  @IsString()
  @Length(0, 100)
  search?: string;
}
export class UpdateRequestDto extends AdminReasonDto {
  @IsInt()
  @Min(1)
  expectedVersion: number;
  @IsIn(['OPEN', 'IN_PROGRESS', 'RESOLVED', 'REJECTED'])
  status: string;
  @ValidateIf((_, value) => value !== undefined)
  @Transform(trim)
  @IsString()
  @Length(3, 5000)
  response?: string;
  @ValidateIf((_, value) => value !== undefined)
  @IsBoolean()
  takeOwnership?: boolean;
}
