const main = document.querySelector('main[data-status-url]');
const button = document.querySelector('#refresh');
let busy = false;
async function refresh() {
  if (!main || main.dataset.past === 'true' || busy) return;
  busy = true; button.disabled = true;
  try {
    const response = await fetch(main.dataset.statusUrl, { signal: AbortSignal.timeout(8000), cache: 'no-store' });
    if (!response.ok) throw new Error('Unavailable');
    const status = await response.json();
    document.querySelector('#status-heading').textContent = status.heading;
    document.querySelector('#status-detail').textContent = status.detail;
    document.querySelector('#status-updated').textContent = status.checkedAt ? `Checked ${new Intl.DateTimeFormat('en-CA', {timeZone:'America/Toronto', hour:'numeric',minute:'2-digit',second:'2-digit'}).format(status.checkedAt * 1000)} Toronto time` : '';
  } catch {
    document.querySelector('#status-heading').textContent = 'Live updates are unavailable';
    document.querySelector('#status-detail').textContent = 'The shared trip times are still shown above. Try again or check GO Transit before travelling.';
    document.querySelector('#status-updated').textContent = '';
  } finally { busy = false; button.disabled = false; }
}
button?.addEventListener('click', refresh);
refresh();
// Refresh only while someone is viewing the page; never imply a cached status is current.
setInterval(() => { if (document.visibilityState === 'visible') refresh(); }, 60000);
document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') refresh(); });
