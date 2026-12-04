import { IsBoolean, IsHexColor, IsIn, IsNotEmpty, IsOptional, IsString, MaxLength } from 'class-validator';

export class UpdateCategoryDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(60)
  @IsOptional()
  name?: string;

  @IsString()
  @MaxLength(40)
  @IsOptional()
  icon?: string;

  @IsHexColor()
  @IsOptional()
  color?: string;

  @IsIn(['EXPENSE', 'INCOME'])
  @IsOptional()
  type?: 'EXPENSE' | 'INCOME';

  @IsString()
  @IsOptional()
  parentId?: string | null;

  @IsBoolean()
  @IsOptional()
  isArchived?: boolean;
}
