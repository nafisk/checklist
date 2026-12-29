const check=(val,reason)=>{if(!val)throw Error(reason)};
check(clockLabel('11:30–12 PM')==='11:30 AM–12:00 PM' && clockLabel('18:00')==='06:00 PM' && clockLabel('2 hours')==='2 hours','time display');
if(!revisionOnLoad){
 theme.value='Midnight';await theme.onchange();
 check(root.dataset.theme==='Midnight'&&revision===0,'appearance without task save');
 theme.value='System';await theme.onchange();
}
const titleAccent=getComputedStyle(document.querySelector('h1 span')).color;
check(['rgb(0, 154, 255)','rgb(0, 105, 180)'].includes(titleAccent),'Finder Blue date');
check(!document.querySelector('#progress'),'no progress badge');
const sections=[...main.querySelectorAll('section:not([hidden])')];
check(sections.length&&sections.every(section=>getComputedStyle(section.matches('.current')?section.querySelector('h2'):section)[section.matches('.current')?'borderBottomWidth':'borderTopWidth']==='1px' &&
 getComputedStyle(section.querySelector('h2'),'::after').content==='none'),'one divider above every date');
if (revisionOnLoad) {
 check(data.deleted.includes('old') && data.groups[0].length===0,'delete persisted');
 check(preferences.layout==='grouped'&&layoutPicker.value==='grouped','column preference restored after reload');
 const task=data.groups[2][0];
 const sunday=dayLists.get('2026-12-20');
 check(data.events?.[task[4]]?.url.endsWith('eid=example') && sunday.querySelector('.when').classList.contains('linked'),'calendar link survived save');
await sunday.querySelector('.eventLink').onclick();
check(revision===revisionOnLoad&&notice.hidden,'event click does not edit');
const [openedID,openedURL]=await bridge.postMessage({action:'calendarFixture'});
check(openedID===task[4]&&openedURL===data.events[task[4]].url,'open the saved calendar event');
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
 const parent=lists[1].firstElementChild;
 const linkedTask=dayLists.get('2026-12-20').firstElementChild;
 const linkedID=linkedTask.dataset.id;
 nestTask(linkedTask,parent);await pending;
 const nestedTask=parent.querySelector('.checkpoint');
 check(!failed&&nestedTask.dataset.id===linkedID&&nestedTask.dataset.time==='6 PM'&&
  nestedTask.querySelector('.stepTime').textContent==='06:00 PM · Check event'&&!nestedTask.querySelector('.eventLink').hidden&&
  baseline.events[linkedID].url===events[linkedID].url,'nest keeps time, id and calendar link');
 moveNote.querySelector('button').click();await pending;
 check(!failed&&linkedTask.isConnected&&linkedTask.querySelector('.when').textContent==='06:00 PM'&&!linkedTask.querySelector('.eventLink').hidden,'undo restores exact schedule');
 parent.querySelector('.more').click();
 const actions=[...activeMenu.panel.querySelectorAll('button')].map(b=>b.textContent).sort();
 check(actions.join('|')==='Add checkpoint|Date and time|Delete|Mark as habit|Rename','task menu actions');
 activeMenu.panel.querySelector('.edit').click();
 check(!activeMenu&&parent.classList.contains('editing'),'menu invokes action');
 parent.querySelector('.task').dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
 const stepKey=(field,key)=>field.dispatchEvent(new KeyboardEvent('keydown',{key,bubbles:true}));
 function addCheckpoint(title){
  parent.querySelector('.addStep').click();
  const field=parent.querySelector('.checkpoint .task');
  field.value=title;stepKey(field,'Enter');
 }
 addCheckpoint('Make notes');
 addCheckpoint('Make notes');
 const steps=parent.querySelectorAll('.checkpoint');
 steps[0].querySelector('input').click();
 steps[1].querySelector('.stepTitle').click();
 const rename=steps[1].querySelector('.task');
 rename.value='Share notes';stepKey(rename,'Enter');
 steps[0].querySelector('.deleteStep').click();undo.click();
 await pending;
 const nested=state(), children=nested.groups[1][0][5];
 check(!failed && !nested.groups[1][0][1] && children[0].done && !children[1].done &&
  children[0].id!==children[1].id && children[1].title==='Share notes','edit and undo nested checks');
 check(rolled(nested,rollPlan(nested,'2026-12-20'),'2026-12-20').groups[1].some(r=>r[5]?.length===2),'carry nested checks');
 showList(baseline);
 const restored=lists[1].firstElementChild;
 check(restored.querySelectorAll('.checkpoint').length===2,'reload checkpoints');
 const master=restored.querySelector('.taskLine input');
 let [first,second]=restored.querySelectorAll('.checkpoint input');
 check(!master.checked && master.indeterminate && first.checked && !second.checked,'partial task stays open');
 const fold=restored.querySelector('.fold'),beforeFold=JSON.stringify(state());
 fold.click();await pending;
 check(restored.querySelector('.checkpoints').hidden&&fold.textContent.includes('1/2')&&fold.getAttribute('aria-expanded')==='false','fold with progress');
 await refreshFolds();
 check((await bridge.postMessage({action:'collapsedParents'})).includes(restored.dataset.id)&&restored.querySelector('.checkpoints').hidden&&JSON.stringify(state())===beforeFold,'fold persists without saving task state');
 fold.click();await pending;
 check(!restored.querySelector('.checkpoints').hidden&&fold.textContent.includes('1/2')&&JSON.stringify(state())===beforeFold,'expand restores steps');
 const moving=second.closest('.checkpoint'),other=lists[1].children[1]||dayLists.get('2026-12-20').firstElementChild;
 const originalOwner=restored.dataset.id,otherID=other.dataset.id,priorRevision=revision;
 moveCheckpoint(moving,other,null);await pending;
 const moved=other.querySelector('.checkpoint');
 const savedChildren=id=>baseline.groups.flat().find(r=>r[4]===id)[5]||[];
 const transferred=child=>child.id===moving.dataset.id;
 check(revision===priorRevision+1&&!savedChildren(originalOwner).some(transferred)&&
  savedChildren(otherID).filter(transferred).length===1,'transfer saved once to the right owner');
 check(master.checked&&moved.dataset.id===moving.dataset.id&&!failed,'reparent updates source and destination in one save');
 await checklistHost.reveal(moving.dataset.id);
 check(moved.classList.contains('widgetFocus')&&moved.querySelector('.grip')===document.activeElement,'focus exact widget child');
 moved.querySelector('.deleteStep').click();undo.click();await pending;
 check(!failed&&other.contains(moved)&&savedChildren(otherID).some(transferred),'transferred checkpoint deletes and restores in its new parent');
 moveCheckpoint(moved,restored,null);await pending;
 check(!failed&&master.indeterminate&&savedRow(restored)[5][1].id===moving.dataset.id,'transfer back preserves identity');
 second=restored.querySelectorAll('.checkpoint input')[1];
 const previousRevision=revision;
 second.click();await pending;
 check(master.checked && revision===previousRevision+1 && baseline.groups[1][0][1],'last checkpoint completes parent in one save');
 first.click();
 check(!master.checked && second.checked,'reopening one step leaves siblings intact');
 master.click();
 check(first.checked && second.checked,'parent checks all');
 master.click();
 check(!first.checked && !second.checked,'parent clears all');
 first.click();
 second.closest('.checkpoint').querySelector('.deleteStep').click();
 check(master.checked,'removing the only incomplete step completes parent');
 undo.click();
 check(!master.checked && first.checked && !second.checked,'undo restores partial completion');
 second.click();
 restored.querySelector('.addStep').click();
 const extra=restored.querySelector('.checkpoint .task');
 check(master.checked,'empty draft leaves parent alone');
 extra.value='Follow up';stepKey(extra,'Enter');
 check(!master.checked,'new checkpoint reopens parent');
 const current=state(), plans=rollPlan(current,'2026-12-20');
 plans.find(p=>p.row[4]===restored.dataset.id).choice='done';
 const completed=rolled(current,plans,'2026-12-20').groups[0].find(r=>r[4]===restored.dataset.id);
 check(completed[5].every(s=>s.done)&&!current.groups[1][0][5][2].done,'rollover finishes steps without changing undo state');
 for(const b of restored.querySelectorAll('.deleteStep'))b.click();
 await pending;
 check(!failed && state().groups[1][0].length===5,'empty child list restores legacy shape');
 const beforeDate=JSON.stringify(baseline.groups);
 const scheduled=dayLists.get('2026-12-20').firstElementChild;
 const priorEvent=JSON.stringify(baseline.events[scheduled.dataset.id]);
 moveToDate(scheduled,'2026-12-24');await pending;
 check(!failed&&baseline.groups[2].some(row=>row[4]===scheduled.dataset.id&&row[2]==='2026-12-24'&&row[3]==='6 PM')&&
       JSON.stringify(baseline.events[scheduled.dataset.id])===priorEvent,'native drop saves only the checklist date');
 moveNote.querySelector('button').click();await pending;
 check(!failed&&JSON.stringify(baseline.groups)===beforeDate,'undo restores exact saved order and original date');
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
check(layoutPicker.value==='grouped','grouped is the default');
await checklistHost.setLayout('single');
const oldGroups=state().groups;
const pause=['Lunch',false,date,'12:00-12:30','lunch',[],'break'];
loadRows([[],[pause],[]]);updateDay();applyLayout();
check(JSON.stringify(state().groups[1])===JSON.stringify([pause]),'preserve break type and range');
check(!lists[1].querySelector('input,.upNext,.addStep'),'break has no task actions');
const breakPlan=rollPlan(state(),'2026-12-20');
check(!breakPlan[0].reviewable&&breakPlan[0].destination===0,'past breaks stay in history');
const dayRows=[['Errands',false,'','','float'],['Review',false,'','5 PM','late'],['Call',false,'','8 AM','early'],['Lunch',false,'','12 PM','noon']];
loadRows([[],dayRows,[]]);updateDay();applyLayout();
const [floating,late,early,noon]=lists[1].children;
check(floating.querySelector('.when').textContent==='Set time','flexible schedule button');
await checklistHost.reveal('float',true);
check(floating.classList.contains('scheduling')&&document.querySelector('.picker input[type=time]'),'widget opens time editor');
activePicker(true);
const y=row=>row.getBoundingClientRect().top;
check(y(early)<y(noon)&&y(noon)<y(late)&&y(late)<y(floating),'chronological timeline then flexible');
check(!early.dataset.band&&floating.dataset.band==='Flexible','no time-of-day headers on timeline');
layoutPicker.value='grouped';await layoutPicker.onchange();
check(early.dataset.band==='Morning'&&noon.dataset.band==='Afternoon'&&late.dataset.band==='Evening','group boundaries');
moveBeside(floating,early,true);
check(document.querySelector('.picker input[type=time]').value==='07:45','proposed time for drop');
activePicker(true);
check(JSON.stringify(state().groups[1])===JSON.stringify(dayRows)&&revision===0,'display and cancelled time change do not reorder or save');
loadRows(oldGroups);updateDay();applyLayout();
const original=state();
const earlier=[...original.groups[0],['Finish',false,'','5 PM','late'],['Start',false,'','09:00-10:00','early']];
const mixed={...original,groups:[earlier,[['Plan the day',false,'','','today']],[
 ['Call',false,'Tue','','t1'],['Brunch',false,'Sun','','su'],['Review',true,'2026-12-22','','t2'],['No date',false,'','','any']
]]};
loadRows(mixed.groups);updateDay();applyLayout();
check(JSON.stringify(state())===JSON.stringify(mixed),'display dates preserve interleaved input order');
await checklistHost.setLayout('single');
const readsDown=()=>{
 const rows=[...lists[1].children].map(el=>el.getBoundingClientRect());
 return rows.length>1&&rows.every((r,i)=>!i||(r.left===rows[0].left&&r.top>=rows[i-1].bottom));
};
await checklistHost.setLayout('grouped');
check(revision===0,'grouping does not save tasks');
check(visibleLists().length===1&&strip.children.length===8,'selected day only');
otherDates.click();
check(JSON.stringify(state())===JSON.stringify(mixed),'changing layout preserves all groups and dates');
check(visibleLists().map(l=>l.parentElement.querySelector('h2').firstChild.textContent).join()==='Today · Saturday,Sunday,Tuesday,No date,Yesterday','daily headings in editor');
otherDates.click();
// Browsing never changes the saved day.
const nav=document.querySelector('.dayControls'),page=document.querySelector('.dayPage');
const browse=document.querySelector('.browseCalendar');
check(nav&&page.hidden&&browse.hidden,'date picker installed only in editor');
await nav.querySelector('[title="Previous day"]').onclick();
check([...page.querySelectorAll('.pastRow > span')].map(el=>el.textContent).join()==='Start,Finish,Example','history sorts by start with flexible tasks last');
check(page.textContent.includes('Example')&&page.textContent.includes('Scheduled')&&
 !page.textContent.includes('Completed')&&page.querySelector('input').disabled,'scheduled rows do not invent completion dates');
const earlierGrip=page.querySelector('.pastRow .grip');
const todayTarget=strip.querySelector('[data-key="2026-12-19"]');
check(earlierGrip&&todayTarget,'unfinished earlier tasks can move to the saved day');
for(const [type,element] of [['pointerdown',earlierGrip],['pointermove',todayTarget],['pointercancel',todayTarget]]){
 const r=element.getBoundingClientRect();
 earlierGrip.dispatchEvent(new PointerEvent(type,{pointerId:9,button:0,bubbles:true,
  clientX:r.left+r.width/2,clientY:r.top+r.height/2}));
 if(type==='pointermove'){
  check(todayTarget.classList.contains('dropTarget'),'open past task highlights Today');
  const copy=document.querySelector('.ghost .pastRow');
  check(copy.querySelector('.grip').getBoundingClientRect().right<copy.querySelector('small').getBoundingClientRect().left,
        'past task grip stays before its time during drag');
 }
}
check(!drag&&!todayTarget.classList.contains('dropTarget')&&revision===0&&JSON.stringify(state())===JSON.stringify(mixed),
 'canceling a drag from history leaves all days unchanged');
await nav.querySelector('[title="Next day"]').onclick();
check(page.hidden&&!root.classList.contains('browsing'),'step back to the live list');
await dayBrowser.visit('2026-12-17');
check(!page.querySelector('.pastRow .grip')&&page.querySelectorAll('.pastRow').length===8&&page.querySelectorAll('.child').length===2&&
 page.textContent.includes('Moved forward')&&page.textContent.includes('→ Dec 22')&&
 page.querySelector('.pastRow').title.includes('5:00'),'saved completion times, grouped steps and moved tasks');
const pastParent=page.querySelector('.pastRow'),pastChild=page.querySelector('.pastRow.child');
for(const width of ['336px','']){
 page.style.width=width;
 const stamp=pastChild.querySelector('small');
 check(pastParent.querySelector('small').getBoundingClientRect().left===stamp.getBoundingClientRect().left&&
       stamp.scrollWidth<=stamp.clientWidth&&stamp.textContent.includes('09:15')&&
       pastParent.querySelector('input').getBoundingClientRect().left<pastChild.querySelector('input').getBoundingClientRect().left,
       'history keeps ranges aligned while nesting checkboxes');
}
await bridge.postMessage({action:'captureFixture',screen:'history'});
await dayBrowser.visit('2026-12-22');
check(page.hidden&&visibleLists()[0]===dayLists.get('2026-12-22')&&visibleLists()[0].children.length===2,'browse scheduled Tuesday');
document.querySelector('h1 button').click();
check(!browse.hidden&&browse.querySelector('[data-day="2026-12-22"].marked'),'calendar marks scheduled dates');
browse.querySelector('.jumpYear').click();
const yearField=browse.querySelector('input');
yearField.value='2008';yearField.form.requestSubmit();
browse.querySelector('.periods button:nth-child(2)').click();
await browse.querySelector('[data-day="2008-02-29"]').onclick();
check(page.textContent.includes('No history')&&document.querySelector('h1').textContent.includes('2008'),'typed year and leap day');
await nav.querySelector('[title="Next day"]').onclick();
check(document.querySelector('h1').textContent.includes('March 1'),'leap day to March');
await dayBrowser.visit('2026-12-31');
await nav.querySelector('[title="Next day"]').onclick();
check(document.querySelector('h1').textContent.includes('January 1, 2027'),'step into a new year');
await nav.querySelector('.stepDays button:nth-child(2)').onclick();
check(page.hidden&&revision===0&&JSON.stringify(state())===JSON.stringify(mixed),'Today without edits');
const tuesday=dayLists.get('2026-12-22');
check(tuesday.children.length===2,'relative and explicit weekdays share a section');
await checklistHost.reveal('t2');
check(activeDate()==='2026-12-22'&&tuesday.offsetWidth&&tuesday.lastElementChild.classList.contains('widgetFocus'),'widget opens matching date and row');
await dayBrowser.visit(date);
move(tuesday.firstElementChild,dayLists.get('2026-12-20'),null);
check(document.querySelector('.picker [data-date="2026-12-20"][aria-pressed=true]')&&revision===0,'drag across scheduled days asks first');
activePicker(true);
check(JSON.stringify(state())===JSON.stringify(mixed),'cancelling date change keeps saved order');
move(tuesday.lastElementChild,lists[1],null);
check(document.querySelector('.picker [data-date="2026-12-19"][aria-pressed=true]')&&revision===0,'moving to Today confirms date');
activePicker(true);
loadRows([[],Array.from({length:6},(_,i)=>['Row '+i,false,'','','number-'+i]),[]]);updateDay();applyLayout();
for(const mode of ['grouped','single']){
 await checklistHost.setLayout(mode);
 check(readsDown(),mode+' reads down');
}
loadRows([[],[['Review the project timeline with the team and confirm next steps',false,'','3:15 PM–5 PM','long',[
 {id:'range-step',title:'Share the updated timeline and collect notes',done:false,time:'11:30 AM–12:30 PM'},
 {id:'flex-step',title:'Review notes',done:false}]]],mixed.groups[2]]);
updateDay();applyLayout();
const long=lists[1].firstElementChild;
for(const [width,clock] of [[620,132],[336,102]]){
 long.style.width=width+'px';
 const bounds=(row,selector)=>row.querySelector(selector).getBoundingClientRect();
 const top=long.querySelector('.taskLine'),[timed,flex]=long.querySelectorAll('.checkpoint');
 const chip=bounds(top,'.when'),stepChip=bounds(timed,'.stepTime');
 check(chip.left===stepChip.left&&chip.width===clock&&stepChip.width===clock&&chip.height===20&&stepChip.height===20,
       'checkpoint ranges stay in the parent time column at '+width);
 for(const step of [timed,flex]){
  check(bounds(step,'.grip').left===bounds(top,'.grip').left,'grips align at '+width);
  check(bounds(step,'input').left===bounds(timed,'input').left&&bounds(step,'input').left>bounds(top,'input').left,
        'only the checkbox and title are nested at '+width);
 }
}
loadRows(original.groups);updateDay();applyLayout();
await bridge.postMessage({action:'stageFixture'});
await refreshSuggestions();
const candidates=suggested.querySelectorAll('input');
check(suggested.querySelectorAll('ul > li').length===3,'one row per suggestion');
check(getComputedStyle(suggested.querySelector('li')).listStyleType==='none' &&
 getComputedStyle(suggested.querySelector('li'),'::before').content==='none','checkbox is the sole suggestion marker');
check(suggested.querySelector('select option').textContent==='11:00 AM–11:30 AM','suggestion time includes minutes');
check(statusLine.textContent===''&&document.querySelector('#appearance').hidden,'quiet footer');
gear.click();
check(!document.querySelector('#appearance').hidden&&!laterButton.hidden,'settings contains add without date');
closeMenu();
await suggested.querySelector('.hideSuggestions').onclick();
check(suggested.hidden&&preferences.hideSuggestions&&revision===0,'hide section without modifying tasks');
gear.click();showSuggestions.checked=true;await showSuggestions.onchange();closeMenu();
check(!suggested.hidden&&suggested.querySelectorAll('.suggestionLine').length===3,'restore suggestions from gear');
await checklistHost.reveal(null);
check(suggested.classList.contains('widgetFocus')&&document.activeElement===candidates[0],'focus suggestions without selecting');
suggested.classList.remove('widgetFocus');
check(candidates.length===3 && suggested.querySelector('.accept').disabled,'explicit selection required');
candidates[0].click();candidates[1].click();
suggested.querySelectorAll('select')[1].value='';
applyLayout();
check(JSON.stringify(state())===JSON.stringify(original),'selections leave tasks unchanged');
check(suggested.querySelector('.accept').textContent==='Add 2','batch count');
await refreshSuggestions();
check(revision===0 && suggested.querySelector('.accept').textContent==='Add 2','refresh retains selections without a save');
await checklistHost.setLayout('single');
check(suggested.querySelector('.accept').textContent==='Add 2'&&suggested.querySelectorAll('select')[1].value==='','switch preserves selections');
await checklistHost.setLayout('grouped');
await checklistHost.setLayout('single');
// Match the widget fixture so the screenshots can be compared directly.
loadRows([mixed.groups[0],[
 ['Plan the day',false,'','10 AM','today',[
  {id:'notes',title:'Review notes',done:true},{id:'dates',title:'Confirm dates',done:false}]],
 ['Book a bike tune-up',false,'','','bike']
],mixed.groups[2]]);
updateDay();applyLayout();
document.activeElement.blur();
for(const animation of document.getAnimations())animation.finish();
await bridge.postMessage({action:'captureFixture'});
nav.querySelector('[title="Choose a date"]').click();
check(!browse.hidden&&browse.getBoundingClientRect().bottom<=innerHeight,'calendar fits editor');
await bridge.postMessage({action:'captureFixture',screen:'calendar'});
document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape'}));
check(browse.hidden,'Escape closes calendar');
loadRows(original.groups);updateDay();applyLayout();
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
await checklistHost.setLayout('single');
await checklistHost.setLayout('grouped');
check(dated.querySelector('input').value==='Keep draft'&&revision===4,'draft survives layout changes');
quickCapture(2,'2026-12-23');
check(dated.querySelector('input').value==='Keep draft','another widget click preserves the draft date');
dayLists.get('2026-12-23').parentElement.querySelector('.cancel').click();
dated.querySelector('.cancel').click();
check(!dated.parentElement.hidden&&activeDate()==='2026-12-22','cancel stays on selected date');
quickCapture(1);
const capture=lists[1].parentElement.querySelector('form');
check(!capture.hidden,'quick capture opens Today');
capture.querySelector('input').value='Unsaved';
check(!await prepareQuit(),'unfinished add blocks quit');resumeEditor();
capture.querySelector('.cancel').click();
if(!main.classList.contains('expanded'))otherDates.click();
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
await row.querySelector('.eventLink').onclick();
check(!saving && notice.hidden,'opening a fresh link waits for save');
const opened=await bridge.postMessage({action:'calendarFixture'});
check(opened[0]===row.dataset.id&&opened[1]==='https://calendar.google.com/calendar/event?eid=example','open sanitized link');
check(await bridge.postMessage({action:'calendar',id:'missing'})===false,'reject missing event');
check(revision===13 && !statusLine.classList.contains('error'),'save acknowledgment '+revision+' '+statusLine.textContent);
return 'reload';
