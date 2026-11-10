import { test } from 'node:test';
import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import { importSPKI, jwtVerify } from 'jose';
import { weatherAuthorization, parseStationWeather } from '../lib/station-weather.js';
test('WeatherKit service tokens use the shared key and expire in ten minutes', async () => {
 const saved = {...process.env}; const pair=generateKeyPairSync('ec',{namedCurve:'prime256v1'});
 try {
 process.env.MAPKIT_PRIVATE_KEY=pair.privateKey.export({type:'pkcs8',format:'pem'}).toString();
 process.env.MAPKIT_KEY_ID='TESTKEY'; process.env.MAPKIT_TEAM_ID='TESTTEAM'; delete process.env.WEATHERKIT_SERVICE_ID;
 await assert.rejects(weatherAuthorization(), /not configured/);
 process.env.WEATHERKIT_SERVICE_ID='com.example.weather';
 const token=await weatherAuthorization();
 const key=await importSPKI(pair.publicKey.export({type:'spki',format:'pem'}).toString(),'ES256');
 const result=await jwtVerify(token,key,{issuer:'TESTTEAM',subject:'com.example.weather'});
 assert.equal(result.protectedHeader.id,'TESTTEAM.com.example.weather');
 assert.equal(result.payload.exp!-result.payload.iat!,600);
 assert.equal(result.protectedHeader.kid,'TESTKEY');
 } finally {process.env=saved;}
});
test('Weather validates readings and restricts attribution to Apple', () => {
 const result=parseStationWeather({currentWeather:{temperature:7,asOf:'2026-11-10T12:00:00Z',windSpeed:12,metadata:{attributionURL:'https://evil.example',providerLogo:'javascript:alert(1)'}}},'BR');
 assert.equal(result.temperatureC,7); assert.equal(result.windKmh,12); assert.equal(result.providerLogo,null);
 assert.equal(result.attributionURL,'https://developer.apple.com/weatherkit/data-source-attribution/');
 assert.throws(()=>parseStationWeather({currentWeather:{temperature:7,asOf:'invalid'}},'BR'));
 assert.throws(()=>parseStationWeather({currentWeather:{temperature:NaN,asOf:'2026-11-10T12:00:00Z'}},'BR'));
});

test('Dedicated weather key leaves MapKit credentials separate and refreshes cached identity', async () => {
 const saved={...process.env}; const pair=generateKeyPairSync('ec',{namedCurve:'prime256v1'});
 try {
  process.env.WEATHERKIT_PRIVATE_KEY=pair.privateKey.export({type:'pkcs8',format:'pem'}).toString();
  process.env.WEATHERKIT_KEY_ID='WEATHERKEY'; process.env.WEATHERKIT_TEAM_ID='WEATHERTEAM';
  process.env.WEATHERKIT_SERVICE_ID='com.example.weather';
  process.env.MAPKIT_PRIVATE_KEY='not the weather key'; process.env.MAPKIT_KEY_ID='MAPKEY';
  const token=await weatherAuthorization();
  const key=await importSPKI(pair.publicKey.export({type:'spki',format:'pem'}).toString(),'ES256');
  const result=await jwtVerify(token,key,{issuer:'WEATHERTEAM',subject:'com.example.weather'});
  assert.equal(result.protectedHeader.kid,'WEATHERKEY');
  const parsed=parseStationWeather({currentWeather:{temperature:13,asOf:'2026-11-10T16:00:00Z',metadata:{attributionURL:'https://developer.apple.com/weatherkit/data-source-attribution/'}}},'UN');
  assert.equal(parsed.attributionURL,'https://developer.apple.com/weatherkit/data-source-attribution/');
 } finally { process.env=saved; }
});


test('Current weather keeps provider units and nullable observation fields', () => {
 const value=parseStationWeather({currentWeather:{temperature:12,asOf:'2026-11-10T17:00:00Z',windSpeed:20,windGust:35,visibility:15000,uvIndex:2,daylight:false,humidity:.65}},'BR');
 assert.equal(value.windGustKmh,35); assert.equal(value.visibilityMeters,15000); assert.equal(value.uvIndex,2); assert.equal(value.daylight,false);
 const missing=parseStationWeather({currentWeather:{temperature:12,asOf:'2026-11-10T17:00:00Z'}},'BR');
 assert.equal(missing.windGustKmh,null); assert.equal(missing.visibilityMeters,null); assert.equal(missing.uvIndex,null); assert.equal(missing.daylight,null);
});
