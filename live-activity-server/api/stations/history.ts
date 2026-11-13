import type {IncomingMessage,ServerResponse} from 'node:http';
import {sendJson} from '../../lib/auth.js';
import {readExternalHistory} from '../../lib/external-history.js';
import {stationCatalog} from '../../lib/station-dashboard.js';

export default async function handler(req:IncomingMessage,res:ServerResponse):Promise<void> {
  res.setHeader('Access-Control-Allow-Origin','*');res.setHeader('Access-Control-Allow-Methods','GET, OPTIONS');
  res.setHeader('Cache-Control','public, s-maxage=300, stale-while-revalidate=300');
  if(req.method==='OPTIONS'){res.statusCode=204;res.end();return;}
  if(req.method!=='GET'){sendJson(res,405,{error:'Method not allowed'});return;}
  const code=new URL(req.url??'/', 'http://localhost').searchParams.get('code')?.trim().toUpperCase();
  const station=code?stationCatalog.find(s=>s.code===code):null;
  if(code&&!station){sendJson(res,404,{error:'Unknown station'});return;}
  const value=await readExternalHistory();
  if(!value){sendJson(res,200,{available:false,source:'https://data.gotrain.cc/',lines:[],trips:[]});return;}
  const stale=Date.now()-Date.parse(value.importedAt)>12*3600000 || Date.now()-Date.parse(value.performanceUpdatedAt)>48*3600000;
  sendJson(res,200,{...value,available:true,stale,lines:station?value.lines.filter(l=>station.lines.includes(l.lineCode)):value.lines,
    // Station-level matching is by line only; these remain whole-trip metrics.
    trips:station?value.trips.filter(t=>station.lines.includes(t.lineCode)):[]});
}
