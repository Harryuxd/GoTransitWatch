import { SignJWT, importPKCS8 } from "jose";
import { Redis } from "@upstash/redis";
import { stationCatalog } from "./station-dashboard.js";

const TTL = 10 * 60 * 1000;
export interface StationWeather {
  stationCode: string; updatedAt: string; temperatureC: number; feelsLikeC: number | null;
  condition: string; humidity: number | null; windKmh: number | null; precipitation: string | null;
  attributionURL: string; providerLogo: string | null;
  windGustKmh: number | null; visibilityMeters: number | null; uvIndex: number | null; daylight: boolean | null;
}
let auth: { token: string; until: number; identity: string } | null = null;
const memory = new Map<string, { at: number; value: StationWeather }>();
const pending = new Map<string, Promise<StationWeather>>();
function client() {
  const url = process.env.UPSTASH_REDIS_REST_URL, token = process.env.UPSTASH_REDIS_REST_TOKEN;
  return url?.startsWith("https://") && token ? new Redis({ url, token }) : null;
}
export async function weatherAuthorization(now = Math.floor(Date.now() / 1000)): Promise<string> {
  const serviceID = process.env.WEATHERKIT_SERVICE_ID?.trim();
  const team = (process.env.WEATHERKIT_TEAM_ID ?? process.env.MAPKIT_TEAM_ID ?? process.env.APNS_TEAM_ID)?.trim();
  const kid = (process.env.WEATHERKIT_KEY_ID ?? process.env.MAPKIT_KEY_ID)?.trim();
  const pem = (process.env.WEATHERKIT_PRIVATE_KEY ?? process.env.MAPKIT_PRIVATE_KEY)?.replace(/\\n/g, "\n").trim();
  if (!serviceID || !team || !kid || !pem) throw new Error("Weather is not configured");
  const identity = `${team}.${serviceID}.${kid}`;
  if (auth?.identity === identity && auth.until > now + 60) return auth.token;
  const key = await importPKCS8(pem, "ES256");
  const token = await new SignJWT({})
    .setProtectedHeader({ alg: "ES256", kid, id: `${team}.${serviceID}` })
    .setIssuer(team).setSubject(serviceID).setIssuedAt(now).setExpirationTime(now + 600).sign(key);
  auth = { token, until: now + 600, identity };
  return token;
}
const finite = (value: unknown): number | null => typeof value === "number" && Number.isFinite(value) ? value : null;
function appleURL(value: unknown, fallback: string | null): string | null {
  if (typeof value !== "string") return fallback;
  try { const url = new URL(value, "https://weatherkit.apple.com"); return url.protocol === "https:" && (url.hostname === "weatherkit.apple.com" || (url.hostname === "developer.apple.com" && url.pathname === "/weatherkit/data-source-attribution/")) ? url.href : fallback; } catch { return fallback; }
}
export function parseStationWeather(raw: unknown, code: string): StationWeather {
  const current = (raw as { currentWeather?: Record<string, unknown> })?.currentWeather;
  if (!current || finite(current.temperature) == null || typeof current.asOf !== "string" || !Number.isFinite(Date.parse(current.asOf))) throw new Error("Weather data unavailable");
  const meta = current.metadata as Record<string, unknown> | undefined;
  return { stationCode: code, updatedAt: current.asOf, temperatureC: Number(current.temperature),
    feelsLikeC: finite(current.temperatureApparent), condition: typeof current.conditionCode === "string" ? current.conditionCode : "Unknown",
    windGustKmh: finite(current.windGust), visibilityMeters: finite(current.visibility), uvIndex: finite(current.uvIndex), daylight: typeof current.daylight === "boolean" ? current.daylight : null,
    humidity: finite(current.humidity), windKmh: finite(current.windSpeed), precipitation: typeof current.precipitationType === "string" ? current.precipitationType : null,
    attributionURL: appleURL(meta?.attributionURL, "https://developer.apple.com/weatherkit/data-source-attribution/")!, providerLogo: appleURL(meta?.providerLogo, null) };
}
export async function getStationWeather(code: string, now = Date.now()): Promise<StationWeather> {
  const station = stationCatalog.find(station => station.code === code);
  if (!station) throw new Error("Unknown station");
  const cached = memory.get(code);
  if (cached && now - cached.at >= 0 && now - cached.at < TTL) return cached.value;
  if (pending.has(code)) return pending.get(code)!;
  const task = (async () => {
    const store = client();
    const key = `station-weather:v2:${code}`;
    const stored = await store?.get<StationWeather>(key).catch(() => null);
    if (stored) { memory.set(code, { at: now, value: stored }); return stored; }
    const token = await weatherAuthorization();
    const url = new URL(`https://weatherkit.apple.com/api/v1/weather/en/${station.lat}/${station.lng}`);
    url.searchParams.set("dataSets", "currentWeather");
    url.searchParams.set("countryCode", "CA");
    const response = await fetch(url, { headers: { Authorization: `Bearer ${token}` }, signal: AbortSignal.timeout(10_000) });
    if (!response.ok) throw new Error("Weather provider unavailable");
    const result = parseStationWeather(await response.json(), code);
    memory.set(code, { at: now, value: result });
    await store?.set(key, result, { ex: TTL / 1000 }).catch(() => undefined);
    return result;
  })();
  pending.set(code, task);
  try { return await task; } finally { pending.delete(code); }
}
