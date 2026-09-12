import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const fixturePath = path.join(__dirname, "..", "fixtures", "content-state-tracking.json");
const fixture = JSON.parse(fs.readFileSync(fixturePath, "utf8"));

const requiredKeys = [
  "kind",
  "routeLabel",
  "departureDate",
  "arrivalDate",
  "lineName",
  "lineCode",
  "statusLabel",
  "statusDetail",
  "fromPlatformText",
  "toPlatformText",
  "stopPlatforms",
  "isInMotion",
  "atStationCode",
  "atStationName",
  "stopCodes",
  "lastPassedIndex",
];

for (const key of requiredKeys) {
  if (!(key in fixture)) {
    console.error(`Missing key: ${key}`);
    process.exit(1);
  }
}

if (typeof fixture.departureDate !== "number" || typeof fixture.arrivalDate !== "number") {
  console.error("Dates must be Swift reference-date numbers");
  process.exit(1);
}

const bytes = Buffer.byteLength(JSON.stringify(fixture), "utf8");
if (bytes > 4096) {
  console.error(`ContentState exceeds 4KB (${bytes} bytes)`);
  process.exit(1);
}

console.log(`Fixture OK (${bytes} bytes)`);
