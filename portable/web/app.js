'use strict';
const $ = id=>document.getElementById(id);
let list, dirty = false;
const note = text=>{$('note').textContent=text;};
function render() {
  $('desk').hidden = !list;
  $('groups').replaceChildren();
  if (!list) return;
  $('date').textContent = list.base.date + ' · ' + list.rows[1].filter(x=>x.done).length + ' of ' + list.rows[1].length + ' done';
  for (const i of [1,0,2]) {
    if (i!==1 && !list.rows[i].length) continue;
    const h = document.createElement('h3');
    h.textContent = ['Earlier · view only','Today','Upcoming · view only'][i];
    $('groups').append(h);
    for (const row of list.rows[i]) {
      const label = document.createElement('label');
      const input = document.createElement('input');
      input.type='checkbox'; input.checked=row.done; input.disabled=i!==1;
      input.onchange=()=>{row.done=input.checked;dirty=true;render();};
      const time = document.createElement('time');
      time.textContent = [i===1?'':row.day,row.time].filter(Boolean).join(' ');
      label.append(input, row.title, time);
      $('groups').append(label);
    }
  }
  note(dirty?'Unsaved edits in this tab.':'Local copy · No edits applied on your Mac.');
}
$('open').onclick=()=>$('file').click();
$('file').onchange=async event=>{
  const file=event.target.files[0]; event.target.value='';
  if (!file || file.size>4000000) return note('Choose a JSON base under 4 MB.');
  try {
    const next=Checklist.load(JSON.parse(await file.text()));
    if (dirty && !confirm('Discard unsaved edits?')) return;
    list=next; dirty=false; $('title').value=''; render();
  } catch (e) {note(e.message);}
};
document.querySelector('form').onsubmit=event=>{
  event.preventDefault();
  const title=$('title').value.trim();
  if (!title) return;
  list.rows[1].push({title,done:false,time:''}); $('title').value='';dirty=true;render();
};
$('save').onclick=()=>{
  try {
    const data=new Blob([JSON.stringify(Checklist.proposal(list))],{type:'application/json'});
    if (data.size>512000) throw Error('Proposal is too large.');
    const a=document.createElement('a');
    a.href=URL.createObjectURL(data); a.download='checklist-proposal.json'; a.click();
    setTimeout(()=>URL.revokeObjectURL(a.href),30000);
    dirty=false;note('Download requested. Confirm the file was saved before closing.');
  } catch (e) {note(e.message);}
};
$('clear').onclick=()=>{
  if (dirty && !confirm('Discard unsaved edits?')) return;
  list=null;dirty=false;$('title').value='';render();note('List closed.');
};
window.addEventListener('beforeunload',e=>{if(dirty){e.preventDefault();e.returnValue=true;}});
if ('serviceWorker' in navigator && location.protocol==='https:') navigator.serviceWorker.register('sw.js');
