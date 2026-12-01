import {
  IsOptional,
  IsString,
  Length,
  MaxLength,
  MinLength,
} from 'class-validator';

export class RefreshDto {
  @IsOptional()
  @IsString()
  @Length(64, 64)
  refreshToken?: string;
}
export class IdentityDto {
  @IsOptional()
  @IsString()
  @MinLength(1)
  @MaxLength(72)
  currentPassword?: string;
  @IsOptional()
  @IsString()
  @MinLength(6)
  @MaxLength(64)
  code?: string;
}
export class ConfirmEnrollmentDto {
  @IsString()
  @Length(6, 6)
  code: string;
}
export class TwoFactorChallengeDto {
  @IsString()
  @Length(64, 64)
  challengeToken: string;
  @IsString()
  @MinLength(6)
  @MaxLength(64)
  code: string;
}
