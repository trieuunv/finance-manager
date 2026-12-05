export const SUPPORTED_CURRENCIES = [
  'VND',
  'USD',
  'EUR',
  'JPY',
  'GBP',
  'SGD',
  'AUD',
  'CAD',
] as const;

export function currencyFractionDigits(currency: string): number {
  return ['VND', 'JPY'].includes(currency.toUpperCase()) ? 0 : 2;
}

export function roundCurrency(amount: number, currency: string): number {
  const factor = 10 ** currencyFractionDigits(currency);
  return Math.round((amount + Number.EPSILON) * factor) / factor;
}
