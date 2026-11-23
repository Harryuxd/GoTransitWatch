import {createLineBadge,createPlatformChip} from './app-chips.js?v=20261110-fa1';
const API='https://go-tracker-live-activity.vercel.app/api/stations/history';
const names={BR:'Barrie',KI:'Kitchener',LE:'Lakeshore East',LW:'Lakeshore West',MI:'Milton',RH:'Richmond Hill',ST:'Stouffville'};
function el(tag,text,cls){const node=document.createElement(tag);if(text!=null)node.textContent=text;if(cls)node.className=cls;return node;}
const date=value=>new Intl.DateTimeFormat('en-CA',{timeZone:'America/Toronto',month:'short',day:'numeric'}).format(new Date(`${value}T12:00:00Z`));
const count=value=>Number.isFinite(value)?value.toLocaleString():'—';
const average=value=>Number.isFinite(value)?`${value.toLocaleString(undefined,{maximumFractionDigits:1})} min`:'—';
const OWN='metrolinx-observations';
const PUBLISHER={credit:'Data by data.gotrain.cc ↗',href:'https://data.gotrain.cc/otp.html',
  note:'Completed source days only. “Within 5 min” uses timed trips; cancellations are listed separately. Early running counts as zero for average delay. Missing records are unknown. These are whole-trip reports, not measured station arrivals or official GO on-time performance.'};
const METROLINX={credit:'Data from the Metrolinx GO feed ↗',href:'https://www.metrolinx.com/en/about-us/open-data',
  note:'Completed days we recorded from the public Metrolinx GO feed. “Within 5 min” uses the delay when a train was first seen stopped at the last station where we observed it. Early trains count as on time, and cancelled trains are not recorded. Trains we did not observe are left out. These are not official GO on-time figures.'};
const percent=value=>value.timedTrips>0?`${Math.round(100*value.withinFiveMinutes/value.timedTrips)}%`:'—';
export function mountExternalHistory(root,{code}={}) {
  if(!root)return {setDepartures(){},setLine(){}};
  let data,query='',selectedLine='',limit=8,departures=[];
  const title=el('h2','Recent train history');title.id='external-history-title';
  root.setAttribute('aria-labelledby',title.id);
  const header=el('header',null,'external-history-heading');
  const heading=el('div');const period=el('span','Recent days','eyebrow');heading.append(period,title);
  const source=el('a',null,'external-history-source');source.target='_blank';source.rel='noopener';source.hidden=true;
  header.append(heading,source);
  const status=el('p','Loading historical train data…','external-history-status');status.setAttribute('role','status');
  const context=el('p',code?'Whole-trip history across the line, separate from this station’s live observations.':'Train-level history across the network, separate from the live station observations above.','external-history-context');
  const lines=el('div',null,'external-history-lines');
  const controls=el('div',null,'external-history-controls');
  const label=el('label','Find a train');const input=el('input');input.type='search';input.placeholder='Train number or destination';input.autocomplete='off';label.append(input);controls.append(label);
  const list=el('div',null,'external-history-trips');list.tabIndex=0;list.setAttribute('aria-label','Train history table. Scroll horizontally for all columns.');
  const more=el('button','Show more trains','external-history-more');more.type='button';
  const note=el('p',null,'external-history-method');note.hidden=true;
  const lineSummary=el('details',null,'external-history-line-summary');lineSummary.append(el('summary','Line performance summaries'),lines);
  root.replaceChildren(header,status,context,...(code?[controls,list,more,lineSummary]:[lines]),note);
  input.addEventListener('input',()=>{query=input.value.trim().toLowerCase();limit=8;renderTrips();});
  more.addEventListener('click',()=>{limit+=8;renderTrips();});
  // A response comes from one source; our own records hold no cancellations and no source pages.
  const own=()=>data?.source===OWN;
  const records=value=>value.timedTrips+(value.cancelledTrips??0);
  function renderTrips(){
    if(!data||!code)return;
    const ours=own();
    const upcoming=new Set(departures.map(d=>`${d.lineCode}|${d.tripNumber}`));
    const rows=(data.trips||[]).filter(t=>(!selectedLine||t.lineCode===selectedLine)&&(!query||`${t.tripNumber} ${t.origin} ${t.destination} ${names[t.lineCode]}`.toLowerCase().includes(query)))
      .filter(t=>records(t)>0).sort((a,b)=>Number(upcoming.has(`${b.lineCode}|${b.tripNumber}`))-Number(upcoming.has(`${a.lineCode}|${a.tripNumber}`))||a.start.localeCompare(b.start)||a.tripNumber.localeCompare(b.tripNumber));
    const table=el('table');table.className='external-history-table';
    const caption=el('caption',`Whole-trip history for trains on ${code==='UN'?'Union’s':"this station’s"} lines. Upcoming train numbers appear first.`);table.append(caption);
    const head=el('thead'),headRow=el('tr');
    for(const text of ['Train & route','Average delay','Within 5 min',...(ours?[]:['Cancelled']),...(code==='UN'?['Historical platform']:[])]){const th=el('th',text);th.scope='col';headRow.append(th);}head.append(headRow);table.append(head);
    const body=el('tbody');
    for(const trip of rows.slice(0,limit)){
      const row=el('tr'),identity=el('td'),name=el('div',null,'external-history-train');
      const link=el(ours?'strong':'a',`${trip.tripNumber}${trip.variant?` (${trip.variant})`:''}`);
      if(!ours){link.href=`https://data.gotrain.cc/otp.html?days=30&trainno=${encodeURIComponent(trip.tripNumber)}`;link.target='_blank';link.rel='noopener';}
      name.append(createLineBadge(trip.lineCode),link);
      identity.append(name);
      // Days backfilled from older samples have no origin or destination.
      const route=[trip.origin,trip.destination].filter(Boolean).join(' → ');
      if(route)identity.append(el('span',route,'external-history-route'));
      identity.append(el('small',`${trip.start.slice(0,5)} · ${trip.schedule} · ${count(trip.timedTrips)} timed trip${trip.timedTrips===1?'':'s'}`));
      const delay=el('td',average(trip.averageDelayMinutes)),ontime=el('td',percent(trip));
      row.append(identity,delay,ontime);
      if(!ours)row.append(el('td',`${count(trip.cancelledTrips)} of ${count(records(trip))}`));
      if(code==='UN'){
        const platform=el('td');
        if(trip.platform){const chip=createPlatformChip(trip.platform.mostUsed,false);chip.setAttribute('aria-label',`Historical platform ${trip.platform.mostUsed}, not a live assignment`);platform.append(chip,el('small',`${trip.platform.observations} of ${trip.platform.total} recorded departures`));}
        else platform.append(el('span','—'),el('small','No Union departure history'));
        row.append(platform);
      }
      body.append(row);
    }
    table.append(body);list.replaceChildren(table);
    if(!rows.length)list.replaceChildren(el('p','No matching historical train records. Try another train number.'));
    more.hidden=rows.length<=limit;more.textContent=`Show more trains (${Math.min(limit,rows.length)} of ${rows.length})`;
  }
  function render(){
    const credit=own()&&data.available?METROLINX:PUBLISHER;
    source.textContent=credit.credit;source.href=credit.href;source.hidden=false;
    note.textContent=credit.note;note.hidden=!data?.available;
    if(!data?.available){period.textContent='Recent days';lines.replaceChildren();list.replaceChildren();lineSummary.hidden=true;status.classList.remove('is-stale');status.textContent='Historical data is temporarily unavailable. You can view the publisher’s tables using the source link.';controls.hidden=true;more.hidden=true;return;}
    controls.hidden=false;lineSummary.hidden=false;
    const ours=own();
    period.textContent=ours?`${count(data.days)} recorded days`:'Up to 30 days';
    status.textContent=`${date(data.from)}–${date(data.to)} · ${ours?(data.stale?'Last recorded days':'Recorded days'):(data.stale?'Last available snapshot':'Historical snapshot')} · Refreshed ${new Intl.DateTimeFormat('en-CA',{timeZone:'America/Toronto',month:'short',day:'numeric',hour:'numeric',minute:'2-digit'}).format(new Date(data.importedAt))} Toronto time`;
    status.classList.toggle('is-stale',Boolean(data.stale));
    const fragment=document.createDocumentFragment();
    for(const line of data.lines.filter(l=>!selectedLine||l.lineCode===selectedLine)){
      const card=el('article',null,'external-history-line');const h=el('h3');h.append(createLineBadge(line.lineCode),el('span',names[line.lineCode]||line.lineCode));
      const metrics=el('dl');
      for(const [value,label] of [[percent(line),'Within 5 min'],[average(line.averageDelayMinutes),'Average delay'],...(ours?[]:[[count(line.cancelledTrips),'Cancelled']])]){const item=el('div');item.append(el('dt',label),el('dd',value));metrics.append(item);}
      card.append(h,metrics,el('p',ours?`${count(line.timedTrips)} timed trips`:`${count(line.timedTrips)} timed trips · ${count(records(line))} known records`));fragment.append(card);
    }
    lines.replaceChildren(fragment);renderTrips();
    if(code==='UN')context.textContent='Whole-trip history on Union’s lines. Historical platforms show the most-used recorded platform, never a confirmed assignment. Check the live departure board before boarding.';
  }
  let loading=false,lastFetch=0;
  async function refresh(){
    if(loading)return;loading=true;lastFetch=Date.now();
    try {
      const response=await fetch(`${API}?own=1${code?`&code=${encodeURIComponent(code)}`:''}`,{headers:{Accept:'application/json'},signal:AbortSignal.timeout(20000)});
      if(!response.ok)throw new Error('History unavailable');
      data=await response.json();render();
    } catch {data=data?.available?{...data,stale:true}:{available:false};render();}
    finally {loading=false;}
  }
  const onVisible=()=>{if(!document.hidden&&Date.now()-lastFetch>=1800000)refresh();};
  const timer=setInterval(onVisible,1800000);
  document.addEventListener('visibilitychange',onVisible);
  window.addEventListener('pagehide',event=>{if(!event.persisted){clearInterval(timer);document.removeEventListener('visibilitychange',onVisible);}},{once:true});
  refresh();
  return {setDepartures(values){departures=Array.isArray(values)?values:[];renderTrips();},setLine(value){selectedLine=value||'';if(data)render();}};
}
