/** Keep the public directory aligned with the app's bundled rail catalog. */
import { readFile, writeFile } from 'node:fs/promises';
const root = new URL('../', import.meta.url);
const swift = await readFile(new URL('Go Transit-Tracker/Models/GOStations.swift', root), 'utf8');
const pattern = /GOStation\(stopCode: "([^"]+)", name: "([^"]+)",\s*latitude: ([\d.-]+), longitude: ([\d.-]+),\s*lines: \[([^\]]*)\]\)/g;
const stations = [...swift.matchAll(pattern)].map(([, code, name, lat, lng, lines]) => ({
  code, name, lat: Number(lat), lng: Number(lng), lines: [...lines.matchAll(/"([^"]+)"/g)].map(match => match[1]),
}));
if (stations.length < 60 || !stations.some(station => station.code === 'UN' && station.lines.length === 7)) {
  throw new Error('Station export incomplete; check Swift catalog format before publishing.');
}
const json = `${JSON.stringify(stations, null, 2)}\n`;
await Promise.all(['site/web/stations/catalog.json', 'live-activity-server/fixtures/station-catalog.json'].map(path => writeFile(new URL(path, root), json)));
console.log(`Exported ${stations.length} GO rail stations.`);
