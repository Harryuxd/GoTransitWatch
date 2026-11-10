import { SignJWT, importPKCS8 } from "jose";

const ORIGINS = new Set([
  "https://gotransitwatch.ca", "https://www.gotransitwatch.ca",
  "https://gotrainwatch.ca", "https://www.gotrainwatch.ca",
]);
// Production must not mint MapKit tokens for localhost, which any local page could claim.
const LOCAL_ORIGINS = new Set(["http://127.0.0.1:8765", "http://localhost:8765"]);
export const MAP_TOKEN_LIFETIME_SECONDS = 600;
export function allowedMapOrigin(origin: string | undefined): string | null {
  if (!origin) return null;
  if (ORIGINS.has(origin)) return origin;
  return process.env.VERCEL_ENV !== "production" && LOCAL_ORIGINS.has(origin) ? origin : null;
}

/** Private signing key never leaves the server. Tokens only authorize MapKit JS at one origin. */
export async function createMapsToken(origin: string, now = Math.floor(Date.now() / 1000)) {
  if (!allowedMapOrigin(origin)) throw new Error("Origin not allowed");
  const privateKey = process.env.MAPKIT_PRIVATE_KEY?.replace(/\\n/g, "\n").trim();
  const keyID = process.env.MAPKIT_KEY_ID?.trim();
  const teamID = (process.env.MAPKIT_TEAM_ID ?? process.env.APNS_TEAM_ID)?.trim();
  if (!privateKey || !keyID || !teamID) throw new Error("Maps authorization is not configured");
  const key = await importPKCS8(privateKey, "ES256");
  const expiresAt = now + MAP_TOKEN_LIFETIME_SECONDS;
  const token = await new SignJWT({ origin, scope: "mapkit_js" })
    .setProtectedHeader({ alg: "ES256", kid: keyID, typ: "JWT" })
    .setIssuer(teamID).setIssuedAt(now).setExpirationTime(expiresAt).sign(key);
  return { token, expiresAt };
}
