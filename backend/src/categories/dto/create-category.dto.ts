import { IsHexColor, IsIn, IsNotEmpty, IsOptional, IsString, MaxLength } from 'class-validator';

export class CreateCategoryDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(60)
  name: string;

  @IsString()
  @IsOptional()
  @MaxLength(40)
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
}
