export const announcementPage = String.raw`<!doctype html>
<html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Announcements · GO transit watch</title>
<style>
*{box-sizing:border-box}body{margin:0;background:#f5f6f2;color:#17251b;font:16px/1.5 system-ui,sans-serif}main{max-width:680px;margin:56px auto;padding:24px}h1{font-size:32px;letter-spacing:-1px;margin:4px 0 12px}p{color:#536057}label{display:block;font-weight:600;margin:20px 0 6px}input,textarea,select,button{font:inherit;border-radius:8px}input,textarea,select{width:100%;padding:12px;border:1px solid #b7c2b9;background:white;color:inherit}textarea{min-height:150px;resize:vertical}button{padding:12px 18px;border:0;background:#1f5735;color:white;font-weight:600;cursor:pointer;margin:12px 8px 0 0}button:disabled{opacity:.45;cursor:default}button.secondary{background:#e0e7df;color:#17251b}section{margin:28px 0;padding:24px;background:white;border:1px solid #dce2da;border-radius:12px}small{color:#536057}#preview{white-space:pre-wrap;overflow-wrap:anywhere}#status{white-space:pre-wrap}summary{cursor:pointer}button:focus-visible,input:focus-visible,textarea:focus-visible,select:focus-visible{outline:3px solid #6c9e38;outline-offset:3px}
</style>
<main><small>GO TRANSIT WATCH · PRIVATE ADMIN</small><h1>Send an app announcement</h1>
<p>Reach devices with notifications and app announcements enabled. Recipients register when they open the updated app. Apple acceptance does not guarantee delivery.</p>
<label for="environment">Environment</label><select id="environment"><option value="sandbox">Development · sandbox</option><option value="production">App Store & TestFlight · production</option></select>
<label for="title">Title</label><input id="title" maxlength="120" autocomplete="off" placeholder="Service update">
<label for="body">Message</label><textarea id="body" maxlength="1500" placeholder="Write an important update for riders."></textarea>
<details><summary>Send a test to your device</summary><label for="token">APNs device token</label><input id="token" autocomplete="off" spellcheck="false"><small>Use the ordinary device token matching the environment, not a Live Activity token.</small><br><button id="test" class="secondary">Send test</button></details>
<button id="prepare">Preview & count recipients</button>
<section id="review" hidden><small id="audience"></small><h2>Notification preview</h2><div id="preview"></div><button id="send">Send announcement</button><button id="cancel" class="secondary">Cancel</button></section>
<p id="status" role="status" aria-live="polite"></p><button id="resume" class="secondary" hidden>Resume last campaign</button>
<small>Keep this page open while sending. Campaigns expire after one hour. Expiration is the delivery cutoff, not a scheduled send time. Use app announcements for outages, maintenance, and important app updates.</small>
</main><script>
const el=id=>document.getElementById(id);let campaign=null,busy=false;
const fields=()=>({title:el('title').value,body:el('body').value,environment:el('environment').value});
function lock(value){busy=value;['test','prepare','send','cancel','resume','title','body','environment','token'].forEach(id=>el(id).disabled=value)}
async function request(body){const response=await fetch(location.pathname,{method:'POST',headers:{'Content-Type':'application/json','X-Announcement-Request':'1'},body:JSON.stringify(body)});const result=await response.json();if(!response.ok)throw new Error(result.error||'Request failed');return result}
function invalidate(){campaign=null;el('review').hidden=true}
['title','body','environment'].forEach(id=>el(id).addEventListener('input',invalidate));
el('cancel').onclick=invalidate;
el('test').onclick=async()=>{lock(true);try{const r=await request({action:'test',...fields(),token:el('token').value.trim()});el('status').textContent=r.message}catch(e){el('status').textContent=e.message}finally{lock(false)}};
el('prepare').onclick=async()=>{lock(true);try{campaign=await request({action:'prepare',...fields()});el('audience').textContent=campaign.environment.toUpperCase()+' · '+campaign.recipients+' eligible devices';el('preview').textContent=campaign.title+'\n\n'+campaign.body;el('review').hidden=false;el('status').textContent='Review the message and audience before sending.'}catch(e){el('status').textContent=e.message}finally{lock(false);el('send').disabled=!campaign||campaign.recipients===0}};
async function send(id){lock(true);el('review').hidden=true;localStorage.setItem('announcementCampaign',id);let offset=0,counts={accepted:0,failed:0,skipped:0,unknown:0};try{while(true){const r=await request({action:'send',campaignID:id,offset});for(const name of Object.keys(counts))counts[name]+=r[name];offset=r.nextOffset;el('status').textContent=offset+' / '+r.total+' processed\n'+counts.accepted+' accepted by Apple · '+counts.failed+' failed · '+counts.skipped+' skipped · '+counts.unknown+' uncertain';if(r.done)break}localStorage.removeItem('announcementCampaign');el('resume').hidden=true;el('status').textContent+='\nFinished. Failed and uncertain attempts are not retried automatically.'}catch(e){el('status').textContent=e.message+'\nResume this campaign within one hour. Already attempted devices will not be sent again.';el('resume').hidden=false}finally{campaign=null;lock(false)}}
el('send').onclick=()=>{if(!campaign||busy)return;if(confirm('Send “'+campaign.title+'” to '+campaign.recipients+' '+campaign.environment+' devices now?'))send(campaign.campaignID)};
el('resume').hidden=!localStorage.getItem('announcementCampaign');el('resume').onclick=()=>{const id=localStorage.getItem('announcementCampaign');if(id&&confirm('Continue the previously confirmed campaign?'))send(id)};
</script></html>`;
