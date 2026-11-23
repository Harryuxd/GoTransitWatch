import {test} from 'node:test';
import assert from 'node:assert/strict';
import {parseHistoryPage,buildExternalHistory,reportedDelay,collectExternalHistory,readExternalHistory,historyStatus} from '../lib/external-history.js';
const now=new Date('2026-11-12T23:00:00Z');
const values=['99:00','-1:00','5:00','5:01','CNCL','–','0:00','1:00'];
function page(kind:'performance'|'platforms',opts:{trip?:string;origin?:string;stamp?:string;values?:string[];days?:number[]}={}) {
 const performance=kind==='performance';
 const dates=opts.days??[12,11,10,9,8,7,6,5];
 const value=opts.values??(performance?values:['20','5 &amp; 6','5 &amp; 6','9 &amp; 10','CNCL','–','5 &amp; 6','-']);
 return `<div class="last-updated">Last updated on ${opts.stamp??'November 12, 2026 at 17:00 EST'}</div><div class="service-section" id="Kitchener"><table><thead><tr><th class="sticky-col">Trip</th><th class="sticky-col">${performance?'Start':'Time'}</th><th class="month-hdr" data-month-start="0" data-month-span="8">Nov</th></tr><tr>${dates.map((d,i)=>`<th class="day-col" data-day-idx="${i}">${d}<br>Th</th>`).join('')}</tr></thead><tbody><tr><td>${opts.trip??'3539 (W)'}</td><td>23:34</td><td>M-F</td>${performance?`<td>00:25</td><td>${opts.origin??'Union Station'}</td>`:''}<td>Mount Pleasant</td>${value.map((v,i)=>`<td class="day-col" data-day-idx="${i}">${v}</td>`).join('')}</tr></tbody></table></div>`;
}
const build=(perf=page('performance'),platforms=page('platforms'),clock=now)=>buildExternalHistory(parseHistoryPage(perf,'performance'),parseHistoryPage(platforms,'platforms'),clock);
test('HTML entities, source dates and signed minute:second values parse correctly',()=>{
 assert.equal(parseHistoryPage(page('performance'),'performance').updatedAt,'2026-11-12T22:00:00.000Z');
 assert.equal(reportedDelay('-0:30'),-30);assert.equal(reportedDelay('CNCL'),'cancelled');assert.equal(reportedDelay('–'),null);assert.equal(reportedDelay('-'),null);
 assert.throws(()=>reportedDelay('2:99'));assert.throws(()=>reportedDelay('unknown'));
});
test('averages clamp early running to zero and exclude missing, cancelled and current-day values',()=>{
 const result=build(),trip=result.trips[0];
 assert.equal(trip.timedTrips,5);assert.equal(trip.cancelledTrips,1);assert.equal(trip.withinFiveMinutes,4);
 assert.equal(trip.averageDelayMinutes,2.2);assert.equal(trip.from,'2026-11-05');assert.equal(trip.to,'2026-11-11');
 assert.equal(result.lines[0].timedTrips,5);
 assert.deepEqual(trip.platform,{mostUsed:'5/6',observations:3,total:4});
});
test('delay distribution buckets split signed delays and average only the late trips',()=>{
 // Allowed signed-second samples: -60 (early guard), 300, 301, 0, 60 → one >5m late at 301s.
 const trip=build().trips[0];
 assert.equal(trip.earlyCount,0);
 assert.equal(trip.onTimeCount,4);
 assert.equal(trip.late5To15Count,1);
 assert.equal(trip.late15To30Count,0);
 assert.equal(trip.late30PlusCount,0);
 assert.equal(trip.averageOfLateMinutes,5);
 // Index 0 maps to the current day and is always excluded, so keep the meaningful samples after it.
 const spread=build(page('performance',{values:['0:00','-2:00','6:00','20:00','40:00','1:00','CNCL','4:00']})).trips[0];
 assert.equal(spread.earlyCount,1);
 assert.equal(spread.late5To15Count,1);
 assert.equal(spread.late15To30Count,1);
 assert.equal(spread.late30PlusCount,1);
 assert.equal(spread.averageOfLateMinutes,22);
});
test('platform records never attach to an inbound trip or a different variant',()=>{
 assert.equal(build(page('performance',{origin:'Kitchener'})).trips[0].platform,null);
 assert.equal(build(page('performance'),page('platforms',{trip:'3539 (E)'})).trips[0].platform,null);
 assert.equal(build(page('performance',{trip:'X3539Q (W)'})).trips[0].tripNumber,'X3539Q');
});
test('schema changes, invalid days, missing timestamps and partial rows reject the import',()=>{
 for(const html of [page('performance').replace('Last updated on','Changed'),page('performance').replace('>Start<','>Changed<'),page('performance',{days:[12,11,9,8,7,6,5,4]}),page('performance',{values:['0:00']})]) assert.throws(()=>parseHistoryPage(html,'performance'));
 assert.throws(()=>build(page('performance',{values:['0:00','unknown',...values.slice(2)]})));
});
test('stale or future source pages reject the refresh instead of replacing the last good import',()=>{
 assert.throws(()=>build(page('performance'),page('platforms'),new Date('2026-11-15T23:00Z')));
 assert.throws(()=>build(page('performance'),page('platforms'),new Date('2026-11-12T21:00Z')));
});
test('duplicate variants reject a double-counting import',()=>{
 const html=page('performance'),body=html.match(/<tbody>([\s\S]*?)<\/tbody>/)![1];
 assert.throws(()=>build(html.replace('</tbody>',`${body}</tbody>`)));
});
test('December/January columns use the source year and remain consecutive',()=>{
 const cross=(kind:'performance'|'platforms')=>page(kind,{stamp:'January 2, 2027 at 17:00 EST',days:[2,1,31,30,29,28,27,26]}).replace('data-month-span="8">Nov','data-month-span="2">Jan</th><th class="month-hdr" data-month-start="2" data-month-span="6">Dec');
 const result=build(cross('performance'),cross('platforms'),new Date('2027-01-02T23:00Z'));
 assert.equal(result.from,'2026-12-26');assert.equal(result.to,'2027-01-01');
});

class FakeStore {
 data=new Map<string,unknown>();ttl=new Map<string,number>();
 async get<T>(k:string){return (this.data.get(k)??null) as T|null;}
 async set(k:string,v:unknown,o?:{ex?:number;nx?:true}){if(o?.nx&&this.data.has(k))return null;this.data.set(k,v);if(o?.ex)this.ttl.set(k,o.ex);return 'OK';}
 async exists(k:string){return this.data.has(k)?1:0;}
 async eval(_s:string,keys:string[]){this.data.delete(keys[0]);return 1;}
}
const KEY='external-history:gotrain-cc:v1';
for(const [name,response,status,wait] of [
 ['403',()=>new Response('',{status:403}),'refused',86400],['429',()=>new Response('',{status:429}),'refused',86400],
 ['503',()=>new Response('',{status:503}),'error',3600],['timeout',()=>{throw new DOMException('timed out','TimeoutError');},'error',3600],
] as [string,()=>Response,string,number][]) test(`a ${name} keeps the snapshot and waits ${wait/3600} h before asking again`,async t=>{
 const client=new FakeStore(),good={...build(),importedAt:'2026-11-10T00:00:00Z'};client.data.set(KEY,good);
 const calls=t.mock.method(globalThis,'fetch',async()=>response());
 await assert.rejects(collectExternalHistory(now,client));
 assert.equal((client.data.get(`${KEY}:status`) as {status:string}).status,status);
 assert.equal(client.ttl.get(`${KEY}:cadence`),wait);
 assert.equal(client.data.get(KEY),good);
 await collectExternalHistory(now,client);
 assert.equal(calls.mock.callCount(),1);
});
test('the last good import is served stale at 10 days and dropped at 31',async()=>{
 const client=new FakeStore(),day=86400000;
 const attempt={status:'refused',attemptedAt:now.toISOString(),httpStatus:403};client.data.set(`${KEY}:status`,attempt);
 for(const [days,kept] of [[10,true],[31,false]] as const){
  client.data.set(KEY,{...build(),importedAt:new Date(now.getTime()-days*day).toISOString()});
  const read=await readExternalHistory(now,()=>client);
  assert.equal(read.value!=null,kept);
  assert.equal(historyStatus(read.value,read.attempt,now),kept?'stale':'refused');
 }
});
test('status is ok only for a fresh import whose last attempt worked',()=>{
 const fresh=build(),ok={status:'ok' as const,attemptedAt:now.toISOString()};
 assert.equal(historyStatus(fresh,ok,now),'ok');
 assert.equal(historyStatus(fresh,{...ok,status:'refused'},now),'stale');
 assert.equal(historyStatus(null,{...ok,status:'error'},now),'error');
 assert.equal(historyStatus(null,null,now),'error');
});
