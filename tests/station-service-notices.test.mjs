import {test} from 'node:test';
import assert from 'node:assert/strict';
import {noticesForStation,noticePeriod,stationServiceStatus} from '../site/web/stations/service-notices.js';
const station={code:'BL',name:'Bloor GO',lines:['KI']};
const now=new Date('2026-11-12T22:00:00Z');
const closure={title:'Kitchener Line Service Adjustments Nov. 14-15',detail:'No GO Transit service at this station due to planned construction.',stationCodes:['BL'],lineCodes:['KI']};
const snapshot=(alerts)=>({alerts,alertsUpdatedAt:now.toISOString()});
test('weekend closure is upcoming today, dated on weekend, removed after weekend',()=>{
 assert.equal(stationServiceStatus(snapshot([closure]),station,now).notice.phase,'upcoming');
 assert.match(stationServiceStatus(snapshot([closure]),station,new Date('2026-11-14T17:00Z')).title,/Check notice for hours/);
 assert.equal(noticesForStation(snapshot([closure]),station,new Date('2026-11-16T17:00Z')).length,0);
});
test('no observations and no notices never establishes closure',()=>assert.equal(stationServiceStatus(snapshot([]),station,now),null));
test('elevator, parking and partial platform closures never suspend station service',()=>{
 for(const detail of ['The parking garage is closed for construction.','The elevator is out of service for repairs.','Platform 1 is closed for maintenance.']) {
  const result=stationServiceStatus(snapshot([{...closure,title:'Maintenance',detail}]),station,now);
  assert.equal(result.notice.closure,false); assert.equal(result.tone,'maintenance');
 }
});
test('line notice about another station never closes this station',()=>{
 const result=stationServiceStatus(snapshot([{...closure,stationCodes:[],detail:'No GO Transit service at Downsview Park GO due to construction.'}]),station,now);
 assert.equal(result.notice.closure,false);
});
test('current station suspension requires fresh independent alert data',()=>{
 const alert={...closure,title:'Station service suspended',detail:'No GO Transit service at this station until further notice.'};
 assert.equal(stationServiceStatus(snapshot([alert]),station,now).tone,'suspended');
 assert.match(stationServiceStatus({alerts:[alert]},station,now).title,/Last reported/);
 assert.equal(stationServiceStatus(snapshot([alert]),station,new Date(now.getTime()+181000)).tone,'maintenance');
 assert.equal(stationServiceStatus(snapshot([alert]),station,now,true).fresh,false);
});
test('headline day range spans month/year with Toronto calendar boundaries',()=>{
 assert.deepEqual(noticePeriod({title:'Nov. 30-Dec. 1: Service adjustments'},now),{start:'2026-11-30',end:'2026-12-01',label:'Nov. 30-Dec. 1',phase:'upcoming'});
 assert.equal(noticePeriod({title:'Dec. 31-Jan. 1: Service adjustments'},new Date('2026-12-30T23:00Z')).end,'2027-01-01');
 assert.equal(noticePeriod(closure,new Date('2026-11-16T04:59Z')).phase,'dated');
});
test('ongoing construction starting on an earlier day is retained',()=>{
 const alert={...closure,title:'Station rehabilitation work starting Wednesday, October 21',detail:'Station doors are under construction until November 20.'};
 assert.equal(noticesForStation(snapshot([alert]),station,now).length,1);
});
test('restored service headline overrides old outage body and duplicate feeds collapse',()=>{
 const restored={...closure,title:'Elevator back in service',detail:'Elevator out of service for repairs.'};
 assert.equal(stationServiceStatus(snapshot([restored]),station,now),null);
 assert.equal(noticesForStation(snapshot([closure,closure]),station,now).length,1);
});
test('station closure differs from station building closure',()=>{
 const alert={...closure,title:'Maintenance',detail:'The station is temporarily closed for maintenance.'};
 assert.equal(stationServiceStatus(snapshot([alert]),station,now).tone,'suspended');
 assert.equal(stationServiceStatus(snapshot([{...alert,detail:'The station building is closed for maintenance.'}]),station,now).notice.closure,false);
});
test('a scoped notice naming this station carries its suspension into the banner',()=>{
 const alert={...closure,detail:'There will be no GO Transit service at Bloor GO. Check construction updates.'};
 assert.equal(stationServiceStatus(snapshot([alert]),station,now).notice.closure,true);
});
