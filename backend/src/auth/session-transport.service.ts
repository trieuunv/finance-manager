import {
  ForbiddenException,
  Injectable,
  UnauthorizedException,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import type { Request, Response, CookieOptions } from 'express';
import { DeviceInfo, SESSION_SECONDS } from './session.service';

@Injectable()
export class SessionTransport {
  constructor(private config: ConfigService) {}
  private allowedOrigins() {
    return (this.config.get<string>('WEB_ORIGINS') ?? '')
      .split(',')
      .map((v) => v.trim())
      .filter(Boolean);
  }
  private checkOrigin(req: Request, required = false) {
    const origin = req.get('Origin');
    if (
      (required && !origin) ||
      (origin && !this.allowedOrigins().includes(origin))
    )
      throw new ForbiddenException('Untrusted browser origin');
  }
  device(req: Request): DeviceInfo {
    this.checkOrigin(req);
    const clean = (value: string) =>
      Array.from(value)
        .filter(
          (char) => char.charCodeAt(0) >= 32 && char.charCodeAt(0) !== 127,
        )
        .join('')
        .trim();
    const userAgent = clean(req.get('User-Agent') ?? '').slice(0, 256);
    return {
      deviceLabel: clean(
        (req.get('X-Device-Name') ?? userAgent) || 'Unknown device',
      ).slice(0, 100),
      userAgent,
    };
  }
  private cookieOptions(): CookieOptions {
    return {
      httpOnly: true,
      secure: this.config.get('NODE_ENV') === 'production',
      sameSite: 'strict',
      path: '/api/v1/auth',
      maxAge: SESSION_SECONDS * 1000,
    };
  }
  deliver<T extends object>(result: T, req: Request, res: Response) {
    res.setHeader('Cache-Control', 'no-store');
    if (req.get('Origin')) {
      this.checkOrigin(req, true);
      const { refreshToken: ignored, ...safe } = result as T & {
        refreshToken?: string;
      };
      if (ignored) res.cookie('fm_refresh', ignored, this.cookieOptions());
      void ignored;
      return safe;
    }
    return result;
  }
  refreshToken(req: Request, supplied?: string): string {
    // Browser requests always use the HttpOnly cookie, never a JS-readable refresh token.
    if (req.get('Origin') || !supplied) {
      this.checkOrigin(req, true);
      const cookie = (req.get('Cookie') ?? '')
        .split(';')
        .map((v) => v.trim())
        .find((v) => v.startsWith('fm_refresh='));
      const token = cookie?.slice('fm_refresh='.length);
      if (!token || !/^[a-f0-9]{64}$/.test(token))
        throw new UnauthorizedException('No refresh session');
      return token;
    }
    return supplied;
  }
  clear(res: Response) {
    const options = this.cookieOptions();
    delete options.maxAge;
    res.clearCookie('fm_refresh', options);
  }
}
