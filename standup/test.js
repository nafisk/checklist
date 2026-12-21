const check=(val,reason)=>{if(!val)throw Error(reason)};
check(clockLabel('11:30–12 PM')==='11:30 AM–12 PM' && clockLabel('18:00')==='6 PM' && clockLabel('2 hours')==='2 hours','time display');
if(!revisionOnLoad){
 theme.value='Midnight';await theme.onchange();
 check(root.dataset.theme==='Midnight'&&revision===0,'appearance without task save');
 theme.value='System';await theme.onchange();
}
const titleAccent=getComputedStyle(document.querySelector('h1 span')).color;
check(['rgb(0, 154, 255)','rgb(0, 105, 180)'].includes(titleAccent),'Finder Blue date');
check(getComputedStyle(document.querySelector('#progress')).color===titleAccent,'matching progress accent');
const rules=[...main.querySelectorAll('section:not([hidden]) h2')].map(h=>getComputedStyle(h,'::after'));
check(rules.length>=1 && rules.every(rule=>rule.backgroundColor===rules[0].backgroundColor &&
 rule.backgroundColor!=='rgba(0, 0, 0, 0)' && parseFloat(rule.width)>0 && parseFloat(rule.height)>0),
 'all visible section headings have matching visible dividers');
if (revisionOnLoad) {
 check(data.deleted.includes('old') && data.groups[0].length===0,'delete persisted');
 check(layout.value==='double'&&root.classList.contains('columns'),'column preference restored after reload');
 const task=data.groups[2][0];
 const sunday=dayLists.get('2026-12-20');
 check(data.events?.[task[4]]?.url.endsWith('eid=example') && sunday.querySelector('.when').classList.contains('linked'),'calendar link survived save');
await sunday.querySelector('.when').onclick();
check(revision===revisionOnLoad&&notice.hidden,'event click does not edit');
check(task[0]==='Changed <example>' && task[1]===true && task[2]==='2026-12-20' && task[3]==='6 PM','edit persisted');
 check(sunday.querySelector('.name').textContent===task[0],'loaded as text');
 const item=sunday.firstElementChild;
 item.querySelector('.edit').click();
 item.querySelector('.task').value='Quit-safe';
 check(await prepareQuit() && revision===14,'flush rename before quit');resumeEditor();
 await bridge.postMessage({action:'fixture'});
 await checkExternal();
 check(lists[1].children.length===1&&revision===15,'external reload');
 const edit=dayLists.get('2026-12-20').firstElementChild;
 edit.querySelector('.edit').click();
 edit.querySelector('.task').value='Recovered';
 await bridge.postMessage({action:'fixture'});
 await checkExternal();
 check(edit.querySelector('.task').value==='Recovered'&&!notice.hidden,'preserve draft');
 check(!await prepareQuit(),'conflict blocks quit');resumeEditor();
 check(await bridge.postMessage({action:'calendar',id:edit.dataset.id})===false,'reject stale calendar click');
 edit.querySelector('.calendar').click();
 const replacement=document.querySelector('.picker .eventURL');
 replacement.value='https://calendar.google.com/calendar/event?eid=recovered';replacement.oninput();
 document.querySelector('.picker .apply').click();
 await pending;
 check(baseline.events[edit.dataset.id].url.endsWith('eid=example'),'reload retains independent saved link');
 await checkExternal(true);
 check(review.open && failed && review.textContent.includes('Calendar link edited'),'review includes link change');
 review.querySelector('input').click();
 await review.querySelector('.primary').onclick();
 check(!failed && lists[1].children.length===2 && revision===17,'both edits retained');
 check(events[edit.dataset.id].url.endsWith('eid=recovered'),'link retained on conflict');
 const before=state();
 const legacy={...before,groups:[
  [['Last Friday',false,'Fri','2 PM','past'],['Last Saturday',false,'Sat','','past2']],
  [['Unscheduled',false,'','','today']],
  [['Next Sunday',false,'Sun','10 AM','future']]
 ]};
 const rolledLegacy=rolled(legacy,rollPlan(legacy,'2026-12-20'),'2026-12-20').groups;
 check(rolledLegacy[0].map(r=>r[2]).join() === '2026-12-18,2026-12-12','past weekdays stay in the past');
 check(rolledLegacy[1].map(r=>r[4]).join() === 'today,future' && rolledLegacy[1][1][3]==='10 AM','carry and promote on Sunday');
 data.previewDate="2026-12-20";updateDay();
 check(!daybar.hidden,'rollover offered');
 await startDay();
 check(review.open && review.querySelectorAll('select').length===2,'review unfinished tasks');
 const decisions=review.querySelectorAll('select');
 decisions[0].value='later';decisions[0].onchange();
 decisions[1].value='done';decisions[1].onchange();
 await review.querySelector('.primary').onclick();
 check(date==='2026-12-20' && state().groups[1][0][3]==='6 PM','Sunday appointment promoted');
 check(state().groups[0][0][1] && state().groups[2][0][2]==='2026-12-21','done and later');
 check(!undoDay.hidden,'undo day available');
 const undoing=undoDay.onclick();
 check(await prepareQuit() && date==='2026-12-19','quit waits for undo');resumeEditor();await undoing;
 check(JSON.stringify({...state(),revision:before.revision})===JSON.stringify(before),'undo rollover returns original ids and rows');
 return 'ok';
}
for(const [raw,begin,end] of [['11–12 AM','23:00','00:00'],['2','',''],['0 AM','',''],['11:30–12 PM','11:30','12:00'],['3:15–5 PM','15:15','17:00'],['11:30 AM–1 PM','11:30','13:00']]){
 let result;
 const {picker}=schedulePicker(document.body,'2026-12-19',raw,1,(d,t)=>result=t,()=>{});
 const inputs=picker.querySelectorAll('input');
 check(inputs[0].value===begin && inputs[1].value===end,'range '+raw);
 picker.querySelector('[data-date="2026-12-20"]').click();picker.querySelector('.apply').click();
 if(begin==='23:00')check(picker.querySelector('.apply').disabled,'overnight interval requires a date');
 else check(result===raw,'date-only change');picker.remove();
}
data.previewDate='2026-12-19';updateDay();
check(layout.closest('header')&&layout.getBoundingClientRect().bottom<=60,'layout control visible in header');
const original=state();
const mixed={...original,groups:[original.groups[0],[['Plan the day',false,'','','today']],[
 ['Call',false,'Tue','','t1'],['Brunch',false,'Sun','','su'],['Review',true,'2026-12-22','','t2'],['No date',false,'','','any']
]]};
loadRows(mixed.groups);updateDay();progress();
check(JSON.stringify(state())===JSON.stringify(mixed),'display dates preserve interleaved input order');
layout.value='single';await layout.onchange();
check(!root.classList.contains('columns')&&getComputedStyle(main).columnCount!=='2','one column');
layout.value='double';await layout.onchange();
check(getComputedStyle(main).columnCount==='2'&&revision===0,'two columns without changing tasks');
check(JSON.stringify(state())===JSON.stringify(mixed),'changing layout preserves all groups and dates');
check(visibleLists().map(l=>l.parentElement.querySelector('h2').firstChild.textContent).join()==='Today · Saturday,Sunday,Tuesday,Unscheduled,Yesterday','daily headings in editor');
const tuesday=dayLists.get('2026-12-22');
check(tuesday.children.length===2,'relative and explicit weekdays share a section');
move(tuesday.firstElementChild,dayLists.get('2026-12-20'),null);
check(document.querySelector('.picker [data-date="2026-12-20"][aria-pressed=true]')&&revision===0,'drag across scheduled days asks first');
activePicker(true);
check(JSON.stringify(state())===JSON.stringify(mixed),'cancelling date change keeps saved order');
loadRows(original.groups);updateDay();progress();
await bridge.postMessage({action:'stageFixture'});
await refreshSuggestions();
const candidates=suggested.querySelectorAll('input');
check(suggested.querySelectorAll('ul > li').length===3,'one bullet per suggestion');
check(candidates.length===3 && suggested.querySelector('.accept').disabled,'explicit selection required');
candidates[0].click();candidates[1].click();
suggested.querySelectorAll('select')[1].value='';
progress();
check(document.querySelector('#progress').textContent==='0 of 1 done','selections excluded from progress');
check(suggested.querySelector('.accept').textContent==='Add 2','batch count');
await refreshSuggestions();
check(revision===0 && suggested.querySelector('.accept').textContent==='Add 2','refresh retains selections without a save');
layout.value='single';await layout.onchange();
check(suggested.querySelector('.accept').textContent==='Add 2'&&suggested.querySelectorAll('select')[1].value==='','switch preserves selections');
layout.value='double';await layout.onchange();
loadRows(mixed.groups);updateDay();progress();
await bridge.postMessage({action:'captureFixture'});
loadRows(original.groups);updateDay();progress();
for(let i=0;i<2;i++){
 lists[0].querySelector('input[type=checkbox]').click();
 await pending;await refreshSuggestions();
 check(suggested.querySelector('.accept').textContent==='Add 2'&&suggested.querySelectorAll('select')[1].value==='',
       'manual edits preserve review selections and explicit No time');
}
await suggested.querySelector('.accept').onclick();
check(state().groups[1].length===1,'approval '+feedback.textContent);
check(revision===3 && state().groups[1][0][3]==='11 AM–11:30 AM' && !state().groups[1][0][1],'approved open task');
check(state().groups[2][0][2]==='2026-12-21' && state().groups[2][0][3]==='','future untimed task');

await suggested.querySelector('[aria-label^=Dismiss]').onclick();
check(suggested.hidden && revision===3,'dismissal does not change tasks');
await feedback.querySelector('button').onclick();
check(!suggested.hidden && revision===3,'undo dismissal');
await suggested.querySelector('[aria-label^=Dismiss]').onclick();
const undoSaving=batchNote.querySelector('button').onclick();
check(await prepareQuit() && revision===4,'quit waits for batch undo');
resumeEditor();await undoSaving;
check(revision===4 && !state().groups[1].length && !state().groups[2].length,'undo approval');

quickCapture(2,'2026-12-22');
const dated=dayLists.get('2026-12-22').parentElement.querySelector('form');
check(!dated.hidden && !dated.parentElement.hidden,'weekday plus opens a dated draft');
dated.querySelector('input').value='Keep draft';
layout.value='single';await layout.onchange();
layout.value='double';await layout.onchange();
check(dated.querySelector('input').value==='Keep draft'&&revision===4,'draft survives layout changes');
quickCapture(2,'2026-12-23');
check(dated.querySelector('input').value==='Keep draft','another widget click preserves the draft date');
dayLists.get('2026-12-23').parentElement.querySelector('.cancel').click();
dated.querySelector('.cancel').click();
check(dated.parentElement.hidden,'cancel hides the empty day');
quickCapture(1);
const capture=lists[1].parentElement.querySelector('form');
check(!capture.hidden,'quick capture opens Today');
capture.querySelector('input').value='Unsaved';
check(!await prepareQuit(),'unfinished add blocks quit');resumeEditor();
capture.querySelector('.cancel').click();
const example=lists[0].firstElementChild;
example.querySelector('.edit').click();
example.querySelector('.task').value='Renamed';
check(!example.querySelector('.grip').hidden&&!example.querySelector('input[type=checkbox]').hidden,'inline controls');
example.querySelector('.task').dispatchEvent(new KeyboardEvent('keydown',{key:'Enter',bubbles:true}));
check(example.querySelector('.name').textContent==='Renamed','existing rename');
example.querySelector('.remove').click();undo.click();
check(lists[0].children.length===1,'restore');
example.querySelector('.remove').click();
const section=lists[1].parentElement;
section.querySelector('.add').click();
section.querySelector('form input').value='New';
section.querySelector('form').requestSubmit();
const row=lists[1].firstElementChild;
row.querySelector('.edit').click();
row.querySelector('.task').value='Changed <example>';
// The self-test WebView is offscreen, so it may not have system focus.
row.querySelector('.task').dispatchEvent(new FocusEvent('blur'));
check(row.querySelector('.name').textContent==='Changed <example>','blur saves title');
row.querySelector('.edit').click();
row.querySelector('.task').value='Cancel me';
row.querySelector('.task').dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
check(row.querySelector('.name').textContent==='Changed <example>','escape');
row.querySelector('input').click();
row.querySelector('.grip').dispatchEvent(new KeyboardEvent('keydown',{key:'ArrowDown',bubbles:true}));
check(lists[2].contains(row),'keyboard move');
row.querySelector('.calendar').click();
document.querySelector('.picker .next').click();
check(document.querySelector('[data-date="2027-01-01"]'),'new year');
document.querySelector('.picker .prev').click();
document.querySelector('[data-date="2026-12-20"]').click();
document.querySelector('.modes button').click();
document.querySelector('[data-time="18:00"]').click();
const eventURL=document.querySelector('.picker .eventURL');
eventURL.value='https://calendar.google.com.evil.example/calendar/event?eid=fake';eventURL.oninput();
check(document.querySelector('.apply').disabled,'reject foreign calendar link');
eventURL.value='https://www.google.com/calendar/event?action=VIEW&eid=example&ctz=America/New_York&tok=dummy';eventURL.oninput();
document.querySelector('.apply').click();
await row.querySelector('.when').onclick();
check(!saving && notice.hidden,'opening a fresh link waits for save');
check(await bridge.postMessage({action:'calendar',id:'missing'})===false,'reject missing event');
check(revision===13 && !statusLine.classList.contains('error'),'save acknowledgment '+revision+' '+statusLine.textContent);
return 'reload';
