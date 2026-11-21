import raw from "./messages.json" with { type: "json" };

export const SUPPORTED_LOCALES = ["en", "fr-CA", "zh-Hans", "zh-Hant", "pa", "es-MX", "hi"] as const;
export type SupportedLocale = (typeof SUPPORTED_LOCALES)[number];
export type MessageKey = keyof typeof raw;

const TABLE: Record<MessageKey, Record<SupportedLocale, string>> = raw;

export function normalizeLocale(input: unknown): SupportedLocale {
  if (typeof input !== "string" || !input.trim()) return "en";
  const t = input.trim();
  const exact = SUPPORTED_LOCALES.find(l => l.toLowerCase() === t.toLowerCase());
  if (exact) return exact;
  const lower = t.toLowerCase();
  if (lower.startsWith("fr")) return "fr-CA";
  if (lower.startsWith("zh-hant") || lower.startsWith("zh-hk") || lower.startsWith("zh-tw")) return "zh-Hant";
  if (lower.startsWith("zh")) return "zh-Hans";
  if (lower.startsWith("pa")) return "pa";
  if (lower.startsWith("es")) return "es-MX";
  if (lower.startsWith("hi")) return "hi";
  return "en";
}

export function isI18nPushEnabled(): boolean {
  const v = process.env.I18N_PUSH_ENABLED;
  return v === undefined || !/^(0|false|off|no)$/i.test(v.trim());
}

export function msg(
  key: MessageKey,
  locale: SupportedLocale | string | undefined,
  params: Record<string, string | number> = {},
): string {
  const loc: SupportedLocale = isI18nPushEnabled() ? normalizeLocale(locale) : "en";
  const entry = TABLE[key];
  let tpl = entry?.[loc];
  if (!tpl) {
    console.warn(`[i18n] missing ${String(key)} for locale=${loc}, falling back to en`);
    tpl = entry?.en ?? String(key);
  }
  return tpl.replace(/\{(\w+)\}/g, (_, k) => String(params[k] ?? `{${k}}`));
}

export const MESSAGES = TABLE;
