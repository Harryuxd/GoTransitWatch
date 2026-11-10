import { createIcon } from './icons.js?v=20261110-fa1';
let gradientID = 0;
/** Web equivalents of GOLineBadge and ShellPlatformChip. */
const lines = {
 LW: ['Lakeshore West', '#98002E'], LE: ['Lakeshore East', '#EE3124'],
 KI: ['Kitchener', '#008652'], MI: ['Milton', '#F58220'],
 BR: ['Barrie', '#003768'], RH: ['Richmond Hill', '#0097A9'], ST: ['Stouffville', '#7C4D25'],
};
export function createLineBadge(code) {
 const line = lines[code];
 const badge = document.createElement('span'); badge.className = 'line-badge app-line-badge';
 badge.style.setProperty('--line-color', line?.[1] || '#3e8314');
 badge.title = line ? `${line[0]} line` : `GO ${code}`;
 badge.setAttribute('role','img'); badge.setAttribute('aria-label', badge.title);
 const mark = document.createElement('span'); mark.className = 'app-line-mark'; mark.setAttribute('aria-hidden','true');
 const label = document.createElement('span'); label.textContent = code; label.setAttribute('aria-hidden','true');
 badge.append(mark,label); return badge;
}
export function createPlatformChip(platform, confirmed = false) {
 const raw = typeof platform === 'string' || typeof platform === 'number' ? String(platform).trim() : '';
 const known = Boolean(raw && !['—','--','Platform --','Platform —'].includes(raw));
 const label = known ? `Platform ${raw.replace(/^platform\s*/i,'').split(/[&/,|]/).map(v=>v.trim().replace(/^P(?=\d)/i,'')).filter(Boolean).slice(0,3).join(' | ')}` : 'Platform —';
 const chip = document.createElement('span');
 chip.className = `app-platform-chip ${known ? confirmed ? 'is-assigned' : 'is-scheduled' : 'is-pending'}`;
 chip.setAttribute('aria-label', known ? `${confirmed ? 'Assigned' : 'Scheduled, not confirmed'} ${label.toLowerCase()}` : 'Platform not available yet');
 const icon = createIcon(known && !confirmed ? 'wand-magic-sparkles' : 'person-walking');
 if (known && !confirmed) {
  const id=`platform-gradient-${++gradientID}`;
  const defs=document.createElementNS(icon.namespaceURI,'defs');
  const gradient=document.createElementNS(icon.namespaceURI,'linearGradient');
  gradient.id=id; gradient.setAttribute('x2','100%');
  ['#a35f00','#c23520','#c31645','#8534af'].forEach((color,index)=>{const stop=document.createElementNS(icon.namespaceURI,'stop');stop.setAttribute('offset',`${index/3*100}%`);stop.setAttribute('stop-color',color);gradient.append(stop);});
  defs.append(gradient);icon.prepend(defs);
  icon.querySelectorAll('path').forEach(path=>path.setAttribute('fill',`url(#${id})`));
 }
 const text = document.createElement('span'); text.textContent=label;
 chip.append(icon,text); return chip;
}
