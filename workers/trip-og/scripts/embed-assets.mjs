import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, '../../..');
const b64 = fs
  .readFileSync(path.join(root, 'legal-site/assets/go-transit-white.png'))
  .toString('base64');
fs.writeFileSync(
  path.join(here, '../src/logo.ts'),
  `export const GO_LOGO_DATA_URL = "data:image/png;base64,${b64}";\n`,
);
const stations = JSON.parse(
  fs.readFileSync(path.join(root, 'legal-site/lib/stations.json'), 'utf8'),
);
fs.writeFileSync(
  path.join(here, '../src/stations.ts'),
  `export const stations = ${JSON.stringify(stations, null, 2)} as Record<string, string>;\n`,
);
console.log('embedded logo + stations.ts');
