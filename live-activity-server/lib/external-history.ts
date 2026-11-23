import {randomUUID} from 'node:crypto';
import {parse, type DefaultTreeAdapterTypes as Tree} from 'parse5';
import {Redis} from '@upstash/redis';
import {decodeSwiftDate,torontoCivilToSwift,torontoParts} from './swift-date.js';

export const HISTORY_SOURCE = 'https://data.gotrain.cc/';
const KEY = 'external-history:gotrain-cc:v1';
const REFRESH_SECONDS = 6 * 3600;
const RETRY_SECONDS = 3600;
/** A 403/429 is the publisher refusing us: ask again a day later, never sooner. */
const REFUSED_RETRY_SECONDS = 24 * 3600;
export const HISTORY_MAX_AGE_SECONDS = 30 * 86400;
const STATUS_KEY = `${KEY}:status`;

export interface HistoryAttempt {status:'ok'|'refused'|'error';attemptedAt:string;httpStatus?:number}
export type HistoryStatus = 'ok'|'stale'|'refused'|'error';
/** The slice of Redis the importer needs, so tests can pass a fake. */
export interface HistoryStore {
  get<T>(key:string):Promise<T|null>;
  set(key:string,value:unknown,opts?:{ex?:number;nx?:true}):Promise<unknown>;
  exists(key:string):Promise<number>;
  eval(script:string,keys:string[],args:string[]):Promise<unknown>;
}
class HistorySourceError extends Error {constructor(readonly httpStatus:number){super(`Historical source HTTP ${httpStatus}`);}}
const MONTHS = ['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
const LINES: Record<string,string> = {'Barrie':'BR','Kitchener':'KI','Lakeshore East':'LE','Lakeshore West':'LW','Milton':'MI','Richmond Hill':'RH','Stouffville':'ST'};
type Node = Tree.Node;
const children = (n: Node): Node[] => 'childNodes' in n ? n.childNodes : [];
const attr = (n: Node, name: string) => 'attrs' in n ? n.attrs.find(a=>a.name===name)?.value ?? '' : '';
const hasClass = (n: Node, name: string) => attr(n,'class').split(/\s+/).includes(name);
const text = (n: Node): string => ('value' in n ? n.value : children(n).map(text).join(' ')).replace(/\s+/g,' ').trim();
function find(n: Node, predicate: (node: Node)=>boolean): Node[] { return children(n).flatMap(c=>predicate(c)?[c]:find(c,predicate)); }
const tag = (n: Node, name: string) => 'tagName' in n && n.tagName === name;
const day = (d: Date) => {const p=torontoParts(d);return `${p.year}-${String(p.month).padStart(2,'0')}-${String(p.day).padStart(2,'0')}`;};

interface Sample {date:string; value:string}
interface Row {lineCode:string; tripNumber:string; variant:string; schedule:string; start:string; end:string|null; origin:string; destination:string; samples:Sample[]}
interface Page {updatedAt:string; rows:Row[]}
export interface Metrics {timedTrips:number; cancelledTrips:number; withinFiveMinutes:number; averageDelayMinutes:number|null; earlyCount:number; onTimeCount:number; late5To15Count:number; late15To30Count:number; late30PlusCount:number; averageOfLateMinutes:number|null}
export interface HistoricalTrip extends Metrics {lineCode:string;tripNumber:string;variant:string;schedule:string;start:string;end:string|null;origin:string;destination:string;from:string|null;to:string|null;platform: {mostUsed:string;observations:number;total:number}|null}
export interface ExternalHistory {version:1;source:string;importedAt:string;performanceUpdatedAt:string;platformsUpdatedAt:string;from:string;to:string;trips:HistoricalTrip[];lines:(Metrics&{lineCode:string})[]}

/** Only full dated source columns are accepted; no dates are inferred from the fetch clock. */
export function parseHistoryPage(html: string, kind: 'performance'|'platforms'): Page {
  if (html.length > 4_000_000) throw new Error('Historical page exceeds size limit');
  const doc=parse(html);
  const stamp=find(doc,n=>hasClass(n,'last-updated'))[0];
  const match=stamp && text(stamp).match(/Last updated on (\w+) (\d{1,2}), (\d{4}) at (\d{1,2}):(\d{2}) (EST|EDT)/);
  if (!match || !MONTHS.some(m=>match[1].startsWith(m))) throw new Error('Historical source timestamp missing');
  const month=MONTHS.findIndex(m=>match[1].startsWith(m))+1;
  const updatedAt=decodeSwiftDate(torontoCivilToSwift({year:+match[3],month,day:+match[2],hour:+match[4],minute:+match[5],second:0})).toISOString();
  const rows: Row[]=[];
  for (const section of find(doc,n=>hasClass(n,'service-section'))) {
    const lineCode=LINES[attr(section,'data-service') || attr(section,'id')];
    if (!lineCode) continue;
    const headers=find(section,n=>tag(n,'thead'))[0];
    if (!headers) throw new Error('Historical table header missing');
    const columns=find(headers,n=>tag(n,'th'));
    const fixed=columns.filter(n=>hasClass(n,'sticky-col'));
    if(text(fixed[0]??headers)!=='Trip' || text(fixed[1]??headers)!==(kind==='performance'?'Start':'Time')) throw new Error('Historical table schema changed');
    const dates=new Map<number,string>();
    for(const group of columns.filter(n=>hasClass(n,'month-hdr'))) {
      const index=MONTHS.indexOf(text(group));
      const offset=Number(attr(group,'data-month-start')), span=Number(attr(group,'data-month-span'));
      if(index<0 || !Number.isInteger(offset) || !Number.isInteger(span) || offset<0 || span<1 || offset+span>31) throw new Error('Invalid historical month columns');
      const year=+match[3]-(index+1>month?1:0);
      for(const column of columns.filter(n=>hasClass(n,'day-col'))) {
        const position=Number(attr(column,'data-day-idx'));
        if(position<offset || position>=offset+span) continue;
        const value=Number(text(column).match(/^\d+/)?.[0]);
        if(value<1 || value>31 || !Number.isFinite(value)) throw new Error('Invalid historical day');
        const date=new Date(Date.UTC(year,index,value,12));
        if(date.getUTCMonth()!==index) throw new Error('Invalid historical calendar date');
        dates.set(position,date.toISOString().slice(0,10));
      }
    }
    if(dates.size<7 || dates.size>31) throw new Error('Historical day columns missing');
    const sorted=[...dates].sort((a,b)=>a[0]-b[0]);
    for(let i=1;i<sorted.length;i++) if(Date.parse(sorted[i-1][1])-Date.parse(sorted[i][1])!==86400000) throw new Error('Historical day columns are not consecutive');
    if(sorted[0][1]!==day(new Date(updatedAt))) throw new Error('Historical table timestamp mismatch');
    for(const body of find(section,n=>tag(n,'tbody'))) for(const tr of children(body).filter(n=>tag(n,'tr'))) {
      const cells=children(tr).filter(n=>tag(n,'td'));
      const expected=kind==='performance'?6:4;
      if(cells.length!==expected+dates.size) throw new Error('Historical row width changed');
      const trip=text(cells[0]).match(/^([A-Z]?\d{3,6}[A-Z]?)(?:\s*\(([^)]+)\))?$/);
      if(!trip) throw new Error('Invalid historical trip number');
      const start=text(cells[1]);
      if(!/^\d{2}:\d{2}(?::\d{2})?$/.test(start)) throw new Error('Invalid historical departure time');
      const samples=cells.slice(expected).map(cell=>{const date=dates.get(Number(attr(cell,'data-day-idx')));if(!date)throw new Error('Historical sample date missing');return {date,value:text(cell)};});
      rows.push({lineCode,tripNumber:trip[1],variant:trip[2]??'',schedule:text(cells[2]),start,end:kind==='performance'?text(cells[3]):null,origin:kind==='performance'?text(cells[4]):'Union Station',destination:text(cells[kind==='performance'?5:3]),samples});
    }
  }
  if(!rows.length) throw new Error('Historical tables unavailable');
  return {updatedAt,rows};
}
export function reportedDelay(value: string): number|'cancelled'|null {
  if(/^CNCL$/i.test(value)) return 'cancelled';
  if(/^[–—-]?$/.test(value)) return null;
  const m=value.match(/^(-?)(\d{1,4}):([0-5]\d)$/);
  if(!m) throw new Error('Unknown historical delay value');
  return (m[1]? -1:1)*(+m[2]*60 + +m[3]);
}
function metric(delays:number[],cancelledTrips:number): Metrics {
  // Signed delay seconds bucketed for the Flighty-style distribution bars. `withinFiveMinutes`
  // keeps its historical meaning (<=5 min late, including early) for existing web consumers.
  const lateDelays=delays.filter(d=>d>300);
  return {
    timedTrips:delays.length,cancelledTrips,
    withinFiveMinutes:delays.filter(d=>d<=300).length,
    averageDelayMinutes:delays.length?Math.round(delays.reduce((a,d)=>a+Math.max(0,d),0)/delays.length/60*10)/10:null,
    earlyCount:delays.filter(d=>d<-60).length,
    onTimeCount:delays.filter(d=>d>=-60 && d<=300).length,
    late5To15Count:delays.filter(d=>d>300 && d<=900).length,
    late15To30Count:delays.filter(d=>d>900 && d<=1800).length,
    late30PlusCount:delays.filter(d=>d>1800).length,
    averageOfLateMinutes:lateDelays.length?Math.round(lateDelays.reduce((a,d)=>a+d,0)/lateDelays.length/60*10)/10:null,
  };
}
function rowKey(row: Row) {return `${row.lineCode}|${row.tripNumber}|${row.variant}|${row.schedule}`;}
export function buildExternalHistory(performance:Page,platforms:Page,now=new Date()):ExternalHistory {
  for(const page of [performance,platforms]) if(now.getTime()-Date.parse(page.updatedAt)>48*3600000 || Date.parse(page.updatedAt)-now.getTime()>300000) throw new Error('Historical source is stale or future-dated');
  const today=day(now), earliest=new Date(Date.parse(`${today}T12:00:00Z`)-30*86400000).toISOString().slice(0,10);
  const allowed=(s:Sample)=>s.date<today && s.date>=earliest;
  const platformRows=new Map(platforms.rows.map(r=>[rowKey(r),r]));
  const lineSamples=new Map<string,{delays:number[];cancelled:number}>();
  const dates=new Set<string>(), unique=new Set<string>();
  const trips:HistoricalTrip[]=[];
  for(const row of performance.rows) {
    const key=rowKey(row);
    if(unique.has(key)) throw new Error('Duplicate historical trip variant');
    unique.add(key);
    const samples=row.samples.filter(allowed), observed:string[]=[], delays:number[]=[];
    let cancelled=0;
    for(const sample of samples) {
      const value=reportedDelay(sample.value);
      if(value==null) continue;
      observed.push(sample.date);dates.add(sample.date);
      if(value==='cancelled') cancelled++;else delays.push(value);
    }
    const line=lineSamples.get(row.lineCode)??{delays:[],cancelled:0};
    line.delays.push(...delays);line.cancelled+=cancelled;lineSamples.set(row.lineCode,line);
    const platformCounts=new Map<string,number>();
    // A platform history row belongs to a Union departure; never attach it to an inbound train.
    const candidate=/^Union Station(?: GO)?$/i.test(row.origin)?platformRows.get(key):undefined;
    const platformRow=candidate && candidate.start.slice(0,5)===row.start.slice(0,5) && candidate.destination===row.destination ? candidate:undefined;
    if(platformRow) for(const sample of platformRow.samples.filter(allowed)) {
      if(/^[–—-]?$/.test(sample.value) || sample.value==='CNCL') continue;
      if(!/^\d{1,2}(?:\s*&\s*\d{1,2})?$/.test(sample.value)) throw new Error('Unknown historical platform value');
      const value=sample.value.replace(/\s*&\s*/g,'/');platformCounts.set(value,(platformCounts.get(value)??0)+1);
    }
    const ranking=[...platformCounts].sort((a,b)=>b[1]-a[1]||a[0].localeCompare(b[0]));
    const platform=ranking.length?{mostUsed:ranking[0][0],observations:ranking[0][1],total:ranking.reduce((sum,p)=>sum+p[1],0)}:null;
    trips.push({lineCode:row.lineCode,tripNumber:row.tripNumber,variant:row.variant,schedule:row.schedule,start:row.start,end:row.end,origin:row.origin,destination:row.destination,...metric(delays,cancelled),from:observed.sort()[0]??null,to:observed.at(-1)??null,platform});
  }
  if(!dates.size) throw new Error('Historical observations unavailable');
  const period=[...dates].sort();
  return {version:1,source:HISTORY_SOURCE,importedAt:now.toISOString(),performanceUpdatedAt:performance.updatedAt,platformsUpdatedAt:platforms.updatedAt,from:period[0],to:period.at(-1)!,trips,lines:[...lineSamples].map(([lineCode,samples])=>({lineCode,...metric(samples.delays,samples.cancelled)}))};
}
function store():HistoryStore {const url=process.env.UPSTASH_REDIS_REST_URL,token=process.env.UPSTASH_REDIS_REST_TOKEN;if(!url||!token)throw new Error('Historical cache unavailable');return new Redis({url,token}) as unknown as HistoryStore;}
async function fetchPage(url:string):Promise<string> {
  const response=await fetch(url,{headers:{Accept:'text/html','User-Agent':'GOTransitWatch/1.0 (+https://gotransitwatch.ca)'},signal:AbortSignal.timeout(12000),redirect:'error'});
  if(!response.ok) throw new HistorySourceError(response.status);
  if(!response.headers.get('content-type')?.includes('text/html'))throw new Error('Historical source is not HTML');
  // Bound streamed input as Content-Length may be absent or compressed.
  const reader=response.body?.getReader();if(!reader)throw new Error('Historical response empty');
  const chunks:Uint8Array[]=[];let length=0;
  try {while(true){const {done,value}=await reader.read();if(done)break;length+=value.length;if(length>4_000_000)throw new Error('Historical page exceeds size limit');chunks.push(value);}}
  finally {await reader.cancel();}
  return Buffer.concat(chunks).toString('utf8');
}
/** A shared six-hour cadence and lock keep public requests away from the publisher. */
export async function collectExternalHistory(now=new Date(),client=store()):Promise<void> {
  const owner=randomUUID();
  if(await client.exists(`${KEY}:cadence`) || !await client.set(`${KEY}:lock`,owner,{nx:true,ex:60})) return;
  try {
    const performance=parseHistoryPage(await fetchPage(`${HISTORY_SOURCE}otp.html`),'performance');
    const platforms=parseHistoryPage(await fetchPage(`${HISTORY_SOURCE}?days=30`),'platforms');
    const value=buildExternalHistory(performance,platforms,now);
    if(value.lines.length!==7) throw new Error('Historical line coverage changed');
    await client.set(KEY,value,{ex:HISTORY_MAX_AGE_SECONDS});
    await client.set(STATUS_KEY,{status:'ok',attemptedAt:now.toISOString()} satisfies HistoryAttempt,{ex:HISTORY_MAX_AGE_SECONDS});
    await client.set(`${KEY}:cadence`,'1',{ex:REFRESH_SECONDS});
    console.log(`[external-history] imported trips=${value.trips.length} through=${value.to}`);
  } catch(error) {
    // Keep the last good snapshot. Failures retry on a timer, never on each rider request.
    const httpStatus=error instanceof HistorySourceError?error.httpStatus:undefined;
    const refused=httpStatus===403||httpStatus===429;
    await client.set(`${KEY}:cadence`,'1',{ex:refused?REFUSED_RETRY_SECONDS:RETRY_SECONDS});
    await client.set(STATUS_KEY,{status:refused?'refused':'error',attemptedAt:now.toISOString(),...(httpStatus?{httpStatus}:{})} satisfies HistoryAttempt,{ex:HISTORY_MAX_AGE_SECONDS});
    throw error;
  } finally {await client.eval("if redis.call('get',KEYS[1]) == ARGV[1] then return redis.call('del',KEYS[1]) else return 0 end",[`${KEY}:lock`],[owner]);}
}
const ageSeconds=(iso:string,now:Date)=>(now.getTime()-Date.parse(iso))/1000;
/** The last good import, if it is under 30 days old, plus what the last attempt said. */
export async function readExternalHistory(now=new Date(),open:()=>HistoryStore=store):Promise<{value:ExternalHistory|null;attempt:HistoryAttempt|null}> {
  try {
    const client=open();
    const [value,attempt]=await Promise.all([client.get<ExternalHistory>(KEY),client.get<HistoryAttempt>(STATUS_KEY)]);
    return {value:value&&ageSeconds(value.importedAt,now)<=HISTORY_MAX_AGE_SECONDS?value:null,attempt};
  } catch {return {value:null,attempt:null};}
}
/** Coarse public status. Raw errors stay in the logs. */
export function historyStatus(value:ExternalHistory|null,attempt:HistoryAttempt|null,now=new Date()):HistoryStatus {
  if(!value) return attempt?.status==='refused'?'refused':'error';
  const aged=ageSeconds(value.importedAt,now)>12*3600||ageSeconds(value.performanceUpdatedAt,now)>48*3600;
  return aged||(attempt!=null&&attempt.status!=='ok')?'stale':'ok';
}
