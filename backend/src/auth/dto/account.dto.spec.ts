import { ValidationPipe } from '@nestjs/common';
import { UpdateProfileDto } from './account.dto';

describe('profile input validation', () => {
  const pipe = new ValidationPipe({
    transform: true,
    whitelist: true,
    forbidNonWhitelisted: true,
  });
  const parse = (body: unknown) =>
    pipe.transform(body, { type: 'body', metatype: UpdateProfileDto });
  it.each([
    { emailVerified: true },
    { email: 'admin@example.com' },
    { appleSubject: 'someone' },
    { sessionVersion: 0 },
    { onboardingCompleted: true },
    { twoFactorEnabled: false },
    { twoFactorSecret: 'attacker-secret' },
    { mfaFailedAttempts: 0 },
    { fullName: '   ' },
    { fullName: null },
    { baseCurrency: null },
    { language: null },
    { avatarUrl: 'javascript:alert(1)' },
  ])('rejects unsafe profile input: %j', async (body) => {
    await expect(parse(body)).rejects.toThrow();
  });
  it('trims names and allows explicit avatar removal', async () => {
    await expect(
      parse({ fullName: '  My name  ', avatarUrl: null }),
    ).resolves.toMatchObject({ fullName: 'My name', avatarUrl: null });
  });
});
