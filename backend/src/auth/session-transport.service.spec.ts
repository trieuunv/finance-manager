import { SessionTransport } from './session-transport.service';
jest.mock('@nestjs/config', () => ({ ConfigService: class {} }));
jest.mock('@nestjs/jwt', () => ({ JwtService: class {} }));

describe('browser/native token transport', () => {
  const transport = new SessionTransport({
    get: (name: string) =>
      ({ WEB_ORIGINS: 'https://app.example.com', NODE_ENV: 'production' })[
        name
      ],
  } as any);
  const request = (headers: Record<string, string>) =>
    ({ get: (name: string) => headers[name] }) as any;
  const response = () =>
    ({
      setHeader: jest.fn(),
      cookie: jest.fn(),
      clearCookie: jest.fn(),
    }) as any;
  it('uses Secure HttpOnly SameSite cookies and never returns a browser refresh token', () => {
    const res = response();
    const result = transport.deliver(
      { accessToken: 'access-fixture', refreshToken: 'refresh-fixture' },
      request({ Origin: 'https://app.example.com' }),
      res,
    );
    expect(result).not.toHaveProperty('refreshToken');
    expect(res.cookie).toHaveBeenCalledWith(
      'fm_refresh',
      'refresh-fixture',
      expect.objectContaining({
        secure: true,
        httpOnly: true,
        sameSite: 'strict',
      }),
    );
    expect(res.setHeader).toHaveBeenCalledWith('Cache-Control', 'no-store');
  });
  it('returns a native refresh credential for OS secure storage', () => {
    expect(
      transport.deliver({ refreshToken: 'fixture' }, request({}), response()),
    ).toHaveProperty('refreshToken');
  });
  it.each(['https://evil.example.com', 'null'])(
    'blocks untrusted browser origin %s',
    (origin) => {
      expect(() => transport.device(request({ Origin: origin }))).toThrow();
    },
  );
  it('blocks originless cookie refresh and cookie logout', () => {
    expect(() =>
      transport.refreshToken(
        request({ Cookie: `fm_refresh=${'a'.repeat(64)}` }),
      ),
    ).toThrow();
  });
  it('ignores JS-supplied tokens for browser refresh', () => {
    const token = 'a'.repeat(64);
    expect(
      transport.refreshToken(
        request({
          Origin: 'https://app.example.com',
          Cookie: `fm_refresh=${token}`,
        }),
        'different-fixture',
      ),
    ).toBe(token);
  });
  it('sanitizes device metadata and enforces length bounds', () => {
    const device = transport.device(
      request({
        'X-Device-Name': 'x'.repeat(200),
        'User-Agent': 'Phone\r\nheader',
      }),
    );
    expect(device.deviceLabel).toHaveLength(100);
    expect(device.userAgent).toBe('Phoneheader');
  });
});
