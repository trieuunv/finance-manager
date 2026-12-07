import { IsOptional, IsString, Matches, MaxLength } from 'class-validator';

export class UpdateTagDto {
  @IsString()
  @MaxLength(50)
  @IsOptional()
  name?: string;

  @IsString()
  @Matches(/^#[0-9A-Fa-f]{6}$/)
  @IsOptional()
  color?: string;
}
