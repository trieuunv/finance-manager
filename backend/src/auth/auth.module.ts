import { OnboardingService } from './onboarding.service';
import { Module } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { JwtModule } from '@nestjs/jwt';
import { PassportModule } from '@nestjs/passport';
import { AccountService } from './account.service';
import { AuthController } from './auth.controller';
import { AuthService } from './auth.service';
import { SecurityController } from './security.controller';
import { SecurityService } from './security.service';
import { SessionTransport } from './session-transport.service';
import { SessionService } from './session.service';
import { JwtStrategy } from './strategies/jwt.strategy';

@Module({
  imports: [
    PassportModule.register({ defaultStrategy: 'jwt' }),
    JwtModule.registerAsync({
      inject: [ConfigService],
      useFactory: (config: ConfigService) => ({
        secret: config.getOrThrow<string>('JWT_SECRET'),
        signOptions: { expiresIn: '15m' },
      }),
    }),
  ],
  controllers: [AuthController, SecurityController],
  providers: [
    OnboardingService,
    AuthService,
    AccountService,
    { provide: 'AppleIdentityVerifier', useExisting: AccountService },
    JwtStrategy,
    SessionService,
    SecurityService,
    SessionTransport,
  ],
  exports: [
    AuthService,
    AccountService,
    'AppleIdentityVerifier',
    JwtStrategy,
    PassportModule,
  ],
})
export class AuthModule {}
