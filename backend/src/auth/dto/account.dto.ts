import { Transform } from 'class-transformer';
import {
  IsEmail,
  IsIn,
  IsNotEmpty,
  IsOptional,
  IsString,
  IsUrl,
  Length,
  MaxLength,
  MinLength,
  ValidateIf,
} from 'class-validator';

export class UpdateProfileDto {
  @ValidateIf((_, value) => value !== undefined)
  @IsString()
  @Transform(({ value }: { value: unknown }) =>
    typeof value === 'string' ? value.trim() : value,
  )
  @Length(1, 100)
  fullName?: string;

  @IsOptional()
  @IsUrl({ protocols: ['https'], require_protocol: true })
  @MaxLength(2048)
  avatarUrl?: string | null;

  @ValidateIf((_, value) => value !== undefined)
  @IsIn(['VND', 'USD', 'EUR', 'JPY', 'GBP', 'SGD', 'AUD', 'CAD'])
  baseCurrency?: string;

  @ValidateIf((_, value) => value !== undefined)
  @IsIn(['vi', 'en'])
  language?: string;
}

export class ChangePasswordDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(72)
  currentPassword: string;
  @IsString()
  @MinLength(8)
  @MaxLength(72)
  newPassword: string;
}

export class ChangeEmailDto {
  @IsEmail()
  @MaxLength(254)
  email: string;
}

export class VerifyEmailDto {
  @IsString()
  @Length(64, 64)
  token: string;
}

export class AppleLoginDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(10000)
  identityToken: string;
  @IsString()
  @Length(64, 64)
  nonce: string;
  @IsOptional()
  @IsString()
  @Length(1, 100)
  fullName?: string;
}

export class LinkAppleDto extends AppleLoginDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(72)
  currentPassword: string;
}

export class UnlinkAppleDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(72)
  currentPassword: string;
}

export class GoogleLoginDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(10000)
  idToken: string;
  @IsOptional()
  @IsString()
  @Length(1, 100)
  fullName?: string;
}

export class LinkGoogleDto extends GoogleLoginDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(72)
  currentPassword: string;
}
