'use strict';
const $ = id=>document.getElementById(id);
let list, dirty = false;
const note = text=>{$('note').textContent=text;};
function appearance(save) {
  document.documentElement.dataset.theme=$('theme').value;
  document.querySelector('meta[name=theme-color]').content=getComputedStyle(document.documentElement).getPropertyValue('--background').trim();
  if(save){
    const message=$('note').textContent;
    render();
    note(message);
    try {
      localStorage.setItem('checklist.theme',$('theme').value);
      localStorage.setItem('checklist.zone',$('zone').value);
    } catch { note('Preferences apply to this tab only.'); }
  }
}
for(const key of ['theme','zone']){
  const choice=$(key);
  try {
    const saved=localStorage.getItem('checklist.'+key);
    if([...choice.options].some(o=>o.value===saved))choice.value=saved;
  } catch {}
  choice.onchange=()=>appearance(true);
}
appearance(false);
function expired() { return list && list.base.date!==Checklist.today(); }
function refreshExpiry() {
  if (!list) return;
  const stale=expired();
  for (const field of document.querySelectorAll('form input,form select')) field.disabled=stale;
  document.querySelector('form button').disabled=stale;
  $('save').textContent=stale?'Save snapshot':'Save proposal';
  if (stale) {
    for (const input of $('groups').querySelectorAll('input')) input.disabled=true;
    note('This list expired. Save a snapshot to keep your edits, then open a fresh base.');
  }
}
window.addEventListener('focus',refreshExpiry);
setInterval(refreshExpiry,60000);
function render() {
  $('desk').hidden = !list;
  $('groups').replaceChildren();
  if (!list) return;
  $('date').textContent = list.base.date + ' · ' + list.rows[1].filter(x=>x.done).length + ' of ' + list.rows[1].filter(x=>x.kind!=='break').length + ' done';
  for (const i of [1,0,2]) {
    if (i!==1 && !list.rows[i].length) continue;
    const h = document.createElement('h3');
    h.textContent = ['Earlier · view only','Today','Upcoming · view only'][i];
    $('groups').append(h);
    const rows=list.rows[i].map(row=>({
      row, day:i===1?list.base.date:agendaDay(row.day,i,list.base.date), minute:startMinute(row.time)
    })).sort((a,b)=>Number(!a.day)-Number(!b.day)||a.day.localeCompare(b.day)||a.minute-b.minute);
    for (const {row} of rows) {
      const habit=row.title.endsWith(' #habit')&&row.title.length>7;
      const title=habit?row.title.slice(0,-7)+' ⟳':row.title;
      const original=list.base.groups[i][list.rows[i].indexOf(row)];
      const atLimit=()=>!Checklist.changed(row,original)&&Checklist.changeCount(list)>=250;
      const label = document.createElement('label');
      const time = document.createElement('time');
      const url=calendarURL(row.event?.url);
      const value=eventLabel(row.time,url?row.event:null,$('zone').value==='local',row.effectiveDay??row.day);
      if(i!==1&&row.day)time.append(row.day+(value?' ':''));
      const [start,end]=clockMinutes(value)||[];
      if(end>start&&end-start<720&&/^\d\d:\d\d [AP]M/.test(value)){
        const suffix=document.createElement('span');
        suffix.className='period';
        suffix.textContent=value.slice(5,8);
        time.append(value.slice(0,5),suffix,value.slice(8));
        time.setAttribute('aria-label',time.textContent);
      }else time.append(value||(!time.textContent&&url?'Calendar':''));
      if(row.kind==='break'){
        label.className='pause';
        label.append('☕︎ ',title);
      }else{
        const input = document.createElement('input');
        input.type='checkbox'; input.checked=row.done; input.disabled=i!==1;
        input.onchange=()=>{
          if(expired()){render();return;}
          if(atLimit()){
            input.checked=row.done;note('Save this batch before making more changes.');return;
          }
          row.done=input.checked;dirty=true;render();
        };
        label.append(input,title);
      }
      const line=document.createElement('div');
      line.className='line';
      if(habit)line.classList.add('habit');
      if(url)line.classList.add('linked');
      if(i===1&&!value&&row.kind!=='break'){
        const field=document.createElement('span'), picker=document.createElement('input');
        field.className='clockField';
        picker.type='time';
        picker.setAttribute('aria-label','Set time in ET for '+title);
        refreshTimeField(picker);
        picker.onchange=()=>{
          if(!picker.value||expired()){render();return}
          if(atLimit()){render();note('Save this batch before making more changes.');return}
          row.time=picker.value;dirty=true;render();
        };
        field.append(picker);line.append(field);
      }else line.append(time);
      line.append(label);
      if(url){
        const open=document.createElement('a');
        open.href=url;open.rel='noopener noreferrer';open.target='_blank';
        open.setAttribute('aria-label','Open calendar event for '+row.title);
        open.textContent='Calendar ↗';line.append(open);
      }
      $('groups').append(line);
    }
  }
  if(!list.rows[1].length)$('groups').querySelector('h3').after('No tasks');
  note(dirty?'Unsaved edits in this tab.':'Local copy · No edits applied on your Mac.');
  refreshExpiry();
}
$('open').onclick=()=>$('file').click();
$('file').onchange=async event=>{
  const file=event.target.files[0]; event.target.value='';
  if (!file || file.size>4000000) return note('Choose a JSON base under 4 MB.');
  try {
    const next=Checklist.load(JSON.parse(await file.text()));
    if (dirty && !confirm('Discard unsaved edits?')) return;
    list=next; dirty=false; clearEntry(); render();
  } catch (e) {note(e.message);}
};
function showEmptyTimes(){
  for(const input of document.querySelectorAll('.clockField input'))refreshTimeField(input);
}
document.querySelector('form').addEventListener('input',showEmptyTimes);
showEmptyTimes();
function clearEntry(){
  document.querySelector('form').reset();
  showEmptyTimes();
  $('kind').onchange();
}
$('kind').onchange=()=>{$('title').placeholder=$('kind').value==='break'?'Break (optional name)':'Add a task for today'};
document.querySelector('form').onsubmit=event=>{
  event.preventDefault();
  const pause=$('kind').value==='break';
  const title=$('title').value.trim()||(pause?'Break':'');
  const start=$('start').value,end=$('end').value;
  const error=rangeError(start,end,pause);
  if(error)return note(error);
  if (expired()) return refreshExpiry();
  if (!Checklist.validTitle(title)) return note('Use a single line of up to 500 characters.');
  if (Checklist.changeCount(list)>=250) return note('Save this batch before adding another task.');
  list.rows[1].push({title,done:false,time:end?start+'-'+end:start,...(pause?{kind:'break'}:{})}); clearEntry();dirty=true;render();
};
$('save').onclick=()=>{
  try {
    let recovery=expired();
    let data=new Blob([JSON.stringify(recovery?Checklist.snapshot(list):Checklist.proposal(list))],{type:'application/json'});
    if (!recovery && data.size>512000) {
      recovery=true;
      data=new Blob([JSON.stringify(Checklist.snapshot(list))],{type:'application/json'});
    }
    const a=document.createElement('a');
    a.href=URL.createObjectURL(data); a.download=recovery?'tasks.json':'checklist-proposal.json'; a.click();
    setTimeout(()=>URL.revokeObjectURL(a.href),30000);
    dirty=false;note(recovery?'Snapshot requested for manual recovery only. Check the download.':'Download requested. Confirm the file was saved before closing.');
  } catch (e) {note(e.message);}
};
$('clear').onclick=()=>{
  if (dirty && !confirm('Discard unsaved edits?')) return;
  list=null;dirty=false;clearEntry();render();note('List closed.');
};
window.addEventListener('beforeunload',e=>{if(dirty){e.preventDefault();e.returnValue=true;}});
if ('serviceWorker' in navigator && location.protocol==='https:') navigator.serviceWorker.register('sw.js');
