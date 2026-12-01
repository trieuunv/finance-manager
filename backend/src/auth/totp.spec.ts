import { decodeBase32, encodeBase32, matchingTotpStep, totp } from './totp';

describe('RFC 6238 authenticator', () => {
  const secret = encodeBase32(Buffer.from('12345678901234567890'));
  it.each([
    [59, '94287082'],
    [1111111109, '07081804'],
    [1111111111, '14050471'],
    [1234567890, '89005924'],
    [2000000000, '69279037'],
    [20000000000, '65353130'],
  ])('matches the published SHA1 test vector at %i', (seconds, expected) => {
    expect(totp(secret, Math.floor(Number(seconds) / 30), 8)).toBe(expected);
  });
  it('round-trips authenticator secrets', () => {
    expect(decodeBase32(secret).toString()).toBe('12345678901234567890');
  });
  it('allows one step of clock drift and rejects old/malformed codes', () => {
    const now = 1700000000000;
    const step = Math.floor(now / 30000);
    expect(matchingTotpStep(secret, totp(secret, step), now)).toBe(step);
    expect(matchingTotpStep(secret, totp(secret, step - 1), now)).toBe(
      step - 1,
    );
    expect(matchingTotpStep(secret, totp(secret, step - 3), now)).toBeNull();
    expect(matchingTotpStep(secret, 'abcdef', now)).toBeNull();
  });
});
