import { SessionService } from './session.service';
import { SecurityService } from './security.service';
import { SecurityController } from './security.controller';
import { SessionTransport } from './session-transport.service';
import { Module } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { JwtModule } from '@nestjs/jwt';
import { PassportModule } from '@nestjs/passport';
import { AuthController } from './auth.controller';
import { AccountService } from './account.service';
import { AuthService } from './auth.service';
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
    AuthService,
    AccountService,
    JwtStrategy,
    SessionService,
    SecurityService,
    SessionTransport,
  ],
  exports: [AuthService, JwtStrategy, PassportModule],
})
export class AuthModule {}
