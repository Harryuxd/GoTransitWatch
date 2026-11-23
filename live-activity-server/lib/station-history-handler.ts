import type {IncomingMessage,ServerResponse} from 'node:http';
import {sendJson} from './auth.js';
import {historyStatus,readExternalHistory} from './external-history.js';
import {stationCatalog} from './station-dashboard.js';

/** GET /api/stations/history, served by api/stations (Vercel Hobby allows 12 functions). */
export async function stationHistoryHandler(req:IncomingMessage,res:ServerResponse):Promise<void> {
  res.setHeader('Access-Control-Allow-Origin','*');res.setHeader('Access-Control-Allow-Methods','GET, OPTIONS');
  res.setHeader('Cache-Control','public, s-maxage=300, stale-while-revalidate=300');
  if(req.method==='OPTIONS'){res.statusCode=204;res.end();return;}
  if(req.method!=='GET'){sendJson(res,405,{error:'Method not allowed'});return;}
  const params=new URL(req.url??'/', 'http://localhost').searchParams;
  const code=params.get('code')?.trim().toUpperCase();
  const station=code?stationCatalog.find(s=>s.code===code):null;
  if(code&&!station){sendJson(res,404,{error:'Unknown station'});return;}
  // Trip Details asks by train number; keep it loose (strip a leading variant letter / zeros).
  const trip=params.get('trip')?.trim().toUpperCase().replace(/^0+(?=\d)/,'');
  const {value,attempt}=await readExternalHistory();
  const status=historyStatus(value,attempt),lastAttemptAt=attempt?.attemptedAt??null;
  if(!value){sendJson(res,200,{available:false,source:'https://data.gotrain.cc/',lines:[],trips:[],status,lastAttemptAt});return;}
  const stale=status!=='ok';
  const tripMatches=(t:(typeof value.trips)[number])=>trip!=null && t.tripNumber.toUpperCase().replace(/^0+(?=\d)/,'')===trip;
  const lineFilter=station?(l:{lineCode:string})=>station.lines.includes(l.lineCode):()=>true;
  sendJson(res,200,{...value,available:true,stale,status,lastAttemptAt,lines:value.lines.filter(lineFilter),
    // By station: whole-trip metrics for the station's lines. By trip: the matching train only.
    trips:trip!=null?value.trips.filter(tripMatches):station?value.trips.filter(t=>station.lines.includes(t.lineCode)):[]});
}
