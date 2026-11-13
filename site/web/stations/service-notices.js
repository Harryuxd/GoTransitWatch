// Public GO notices are separate from train observations. Missing trains never mean closed.
const months = ['jan','feb','mar','apr','may','jun','jul','aug','sep','oct','nov','dec'];
const monthPattern = '(Jan(?:uary)?|Feb(?:ruary)?|Mar(?:ch)?|Apr(?:il)?|May|Jun(?:e)?|Jul(?:y)?|Aug(?:ust)?|Sep(?:tember)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?)\\.?';
const datePattern = new RegExp(`${monthPattern}\\s+(\\d{1,2})(?:\\s*[-–]\\s*(?:${monthPattern}\\s*)?(\\d{1,2}))?`, 'i');
function dayKey(date) { return new Intl.DateTimeFormat('en-CA', {timeZone:'America/Toronto',year:'numeric',month:'2-digit',day:'2-digit'}).format(date); }
function calendarDay(year, month, day) { return `${year}-${String(month).padStart(2,'0')}-${String(day).padStart(2,'0')}`; }
export function noticePeriod(notice, now = new Date()) {
  // Publication timestamps aren't closure dates. Use the notice's explicit headline dates.
  if (/\bstarting\b|\bstarts\b|\beffective\b/i.test(notice.title || '')) return null;
  const match = String(notice.title || '').match(datePattern);
  if (!match) return null;
  const month = months.indexOf(match[1].slice(0,3).toLowerCase()) + 1;
  const currentYear = Number(dayKey(now).slice(0,4));
  const explicitYear = String(notice.title).match(/\b(20\d{2})\b/);
  let year = explicitYear ? Number(explicitYear[1]) : currentYear;
  if (!explicitYear) {
    const delta = Date.UTC(year,month-1,Number(match[2]),12)-now.getTime();
    if (delta > 183*86400000) year--;
    else if (delta < -183*86400000) year++;
  }
  const endMonth = match[3] ? months.indexOf(match[3].slice(0,3).toLowerCase())+1 : month;
  const start = calendarDay(year,month,Number(match[2]));
  const end = calendarDay(year+(endMonth<month?1:0),endMonth,Number(match[4] || match[2]));
  return {start,end,label:match[0],phase:dayKey(now)<start?'upcoming':dayKey(now)>end?'expired':'dated'};
}
export function noticesForStation(snapshot, station, now = new Date()) {
  if (!station) return [];
  const unique = new Map();
  for (const raw of Array.isArray(snapshot?.alerts) ? snapshot.alerts : []) {
    const explicit = Array.isArray(raw.stationCodes) ? raw.stationCodes : [];
    if (!(explicit.length ? explicit.includes(station.code) : (raw.lineCodes || []).some(line=>station.lines.includes(line)))) continue;
    if (raw.endsAt && Date.parse(raw.endsAt) <= now.getTime()) continue;
    const title = typeof raw.title === 'string' ? raw.title : 'Service notice';
    const detail = typeof raw.detail === 'string' ? raw.detail.replace(/([A-Za-z0-9]{2}[.!?])(?=[A-Z][a-z])/g,'$1 ') : '';
    const period = noticePeriod({title},now);
    if (period?.phase === 'expired') continue;
    const corpus = `${title}. ${detail}`;
    const restored = /back in service|service (?:has )?resumed|reopened/i.test(title);
    // Only a station-scoped notice explicitly suspending service can affect its status.
    // Line-wide notices can describe closures elsewhere, and parking/elevators aren't trains.
    const suspension = !restored && explicit.includes(station.code) && /no GO (?:Transit|train) service at this station\b/i.test(corpus);
    const namedSuspension = !restored && explicit.includes(station.code) && new RegExp(`no GO (?:Transit|train) service at [^.]*?${station.name.replace(/ GO$/, '').replace(/[.*+?^${}()|[\]\\]/g,'\\$&')}\\b`,'i').test(corpus);
    const stationClosed = !restored && explicit.includes(station.code) && /\bstation (?:is |is temporarily |temporarily )?(?:closed|out of service)\b/i.test(corpus);
    const closure = suspension || namedSuspension || stationClosed;
    const maintenance = !restored && /construction|maintenance|repairs|rehabilitation|closure|closed|out of service|service adjustments/i.test(corpus);
    const future = period?.phase === 'upcoming' || /\bwill\b|upcoming|tomorrow|this weekend/i.test(corpus);
    const phase = period?.phase === 'upcoming' ? 'upcoming' : closure ? (period ? 'dated' : future ? 'notice' : 'active') : 'notice';
    const label = closure ? `${phase==='upcoming'?'Upcoming · ':''}${stationClosed?'Station closed':`No GO ${/no GO Transit service/i.test(corpus)?'Transit':'train'} service`}${period?` · ${period.label}`:''}` : maintenance ? `${period?.phase==='upcoming'?'Upcoming works':'Maintenance notice'}${period?` · ${period.label}`:''}` : 'Service notice';
    const notice = {...raw,title,detail,period,closure,maintenance,phase,label};
    const key = `${title}|${detail}`.toLowerCase().replace(/[^a-z0-9|]+/g,'');
    if (!unique.has(key)) unique.set(key,notice);
  }
  return [...unique.values()].sort((a,b)=>Number(b.closure)-Number(a.closure)||Number(b.maintenance)-Number(a.maintenance));
}
export function stationServiceStatus(snapshot, station, now = new Date(), failed = false) {
  const notices = noticesForStation(snapshot,station,now);
  const updated = Date.parse(snapshot?.alertsUpdatedAt);
  const fresh = !failed && Number.isFinite(updated) && now.getTime()-updated <= 180000 && updated-now.getTime() <= 60000;
  const notice = notices.find(n=>n.closure && n.phase==='active') || notices.find(n=>n.closure && n.phase==='dated') || notices.find(n=>n.closure) || notices.find(n=>n.maintenance);
  if (!notice) return null;
  let title = notice.label, tone = 'maintenance';
  if (notice.closure && fresh && notice.phase==='active') tone='suspended';
  else if (notice.closure && notice.phase==='dated') {
    // A day-level headline doesn't establish exact closure hours. Keep that uncertainty visible.
    title = `${title} · Check notice for hours`;
  }
  if (!fresh) title = `Last reported · ${title}`;
  return {title,tone,detail:notice.detail,notice,fresh};
}
