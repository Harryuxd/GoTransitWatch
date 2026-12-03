import {test} from 'node:test';
import assert from 'node:assert/strict';
import {publicNoticeSnapshot, publicTrainSnapshot} from '../lib/station-dashboard.js';
const now=new Date('2026-11-12T22:00:00Z');
const feed=(TimeStamp='2026-11-12 16:59:50')=>({Metadata:{TimeStamp,ErrorCode:'200'},Messages:{Message:[{Code:'notice1',SubjectEnglish:'Station closed',BodyEnglish:'The station is closed for maintenance.',Stops:[{Code:'BL'}]}]}});
test('notice freshness comes from its own source timestamp and duplicated feeds collapse',()=>{
 const result=publicNoticeSnapshot([feed(),feed('2026-11-12 16:59:40')],now);
 assert.equal(result.updatedAt,'2026-11-12T21:59:40.000Z');
 assert.equal(result.alerts.length,1); assert.deepEqual(result.alerts[0].stationCodes,['BL']);
});
test('stale, missing, future and unauthorized notice sources cannot refresh status',()=>{
 for(const time of ['2026-11-12 16:50:00','','2026-11-12 17:05:00']) assert.throws(()=>publicNoticeSnapshot([feed(time)],now));
 assert.throws(()=>publicNoticeSnapshot([{...feed(),Metadata:{TimeStamp:'2026-11-12 17:00:00',ErrorCode:'401'}}],now));
 assert.throws(()=>publicNoticeSnapshot([],now));
});
test('fresh overnight 204 train feed records an empty board without inventing trains',()=>{
 const result=publicTrainSnapshot({Metadata:{TimeStamp:'2026-11-12 16:59:50',ErrorCode:'204'},Trips:null},[],now);
 assert.equal(result.sourceAt,'2026-11-12T21:59:50.000Z');
 assert.deepEqual(result.observations,[]);
 for(const metadata of [
   {TimeStamp:'2026-11-12 16:50:00',ErrorCode:'204'},
   {TimeStamp:'2026-11-12 16:59:50',ErrorCode:'401'},
   {TimeStamp:'2026-11-12 16:59:50',ErrorCode:'200'},
   {ErrorCode:'204'},
 ]) assert.throws(()=>publicTrainSnapshot({Metadata:metadata,Trips:null},[],now));
});
