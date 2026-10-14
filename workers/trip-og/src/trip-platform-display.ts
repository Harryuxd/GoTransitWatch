/** Port of `ShellPlatformChip.displayLabel` / `isScheduledPlatform` (train + bus). */

export function isScheduledPlatform(raw: string | null | undefined): boolean {
  if (!raw) return false;
  const lower = raw.toLowerCase();
  if (
    (lower.startsWith('platform ') ||
      lower.startsWith('gate ') ||
      lower.startsWith('zone ')) &&
    !lower.includes('scheduled') &&
    !lower.includes('predicted')
  ) {
    return false;
  }
  return lower.includes('scheduled') || lower.includes('predicted');
}

function stripLeadingPlatformLetter(value: string): string {
  let clean = value;
  const lower = clean.toLowerCase();
  if (lower.startsWith('scheduled platform ')) {
    clean = clean.slice(19).trim();
  } else if (lower.startsWith('platform ')) {
    clean = clean.slice(9).trim();
  } else if (lower.startsWith('scheduled gate ')) {
    clean = clean.slice(15).trim();
  } else if (lower.startsWith('gate ')) {
    clean = clean.slice(5).trim();
  }
  if (
    clean.length > 1 &&
    (clean.toUpperCase().startsWith('P') || clean.toUpperCase().startsWith('G')) &&
    /\d/.test(clean.charAt(1))
  ) {
    return clean.slice(1);
  }
  return clean;
}

function platformNumber(raw: string): string | null {
  let trimmed = raw.trim();
  if (!trimmed) return null;
  const scheduledSuffix = trimmed.match(/^(.+?)\s*·\s*Scheduled$/i);
  if (scheduledSuffix) {
    trimmed = scheduledSuffix[1].trim();
  }
  const lower = trimmed.toLowerCase();
  if (lower.includes(' · was ')) {
    return platformNumber(trimmed.split(' · was ')[0] ?? '');
  }
  if (lower.startsWith('platform ')) return trimmed.slice(9).trim();
  if (lower.startsWith('gate ')) return trimmed.slice(5).trim();
  return trimmed;
}

export function platformDisplayLabel(
  raw: string | null | undefined,
  isBus: boolean,
): string | null {
  if (!raw) return null;
  const trimmed = raw.trim();
  if (!trimmed || trimmed === '—' || trimmed === '--') return null;

  const lower = trimmed.toLowerCase();
  if (lower.startsWith('zone ') || lower.startsWith('gate ') || lower.startsWith('bay ')) {
    return trimmed;
  }

  const number = platformNumber(raw)?.trim();
  if (!number) return null;

  const separators = /[&/,]/;
  const tokens = number
    .split(separators)
    .map((t) => stripLeadingPlatformLetter(t.trim()))
    .filter(Boolean);
  if (!tokens.length) return null;
  const prefix = isBus ? 'Gate ' : 'Platform ';
  if (tokens.length >= 2) {
    return prefix + tokens.slice(0, 3).join(' | ');
  }
  return `${prefix}${tokens[0]}`;
}
