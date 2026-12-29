// Installed by the Mac editor after the checklist loads. The date being
// inspected is independent of the live list's date, revision and save queue.
window.dayBrowser = (function () {
 // Only the native editor fills the window. Embedded briefs size to their content.
 document.body.style.minHeight='100vh';
 const header=document.querySelector('header'), title=header.querySelector('h1');
 const controls=make('nav',header,'dayControls');
 controls.setAttribute('aria-label','Browse checklist dates');
 const buttons=make('div',controls,'stepDays');
 const page=make('div',header.parentElement,'dayPage');
 main.after(page);
 page.hidden=true;
 page.setAttribute('aria-live','polite');
 const picker=make('div',document.body,'browseCalendar');
 picker.hidden=true;
 picker.setAttribute('role','dialog');
 picker.setAttribute('aria-label','Choose a date');
 let selected=null, request=0, monthStart, opener;
 const shown=()=>selected||activeDate();
 const format=(d,options)=>d.toLocaleDateString('en-US',{...options,timeZone:'UTC'});
 const longDay=d=>format(d,{dateStyle:'full'});
 const label=d=>format(d,{month:'short',day:'numeric',...(d.getUTCFullYear()!==asDay(shown()).getUTCFullYear()?{year:'numeric'}:{})});
 const within=d=>d.getUTCFullYear()>=1000&&d.getUTCFullYear()<=9999;
 const history=day=>bridge.postMessage({action:'dayHistory',day});
 function button(parent,text,run,cls=''){
  const b=make('button',parent,cls,text);
  b.type='button';b.onclick=run;return b;
 }
 function icon(parent,name,path,run){
  const b=action(parent,'',path);
  b.title=name;b.setAttribute('aria-label',name);b.onclick=run;return b;
 }
 const back='M15 5l-7 7 7 7',forward='M9 5l7 7-7 7';
 const prev=icon(buttons,'Previous day',back,()=>step(-1));
 button(buttons,'Today',()=>{
  strip.dataset.first='';
  return visit(todayET());
 });
 const next=icon(buttons,'Next day',forward,()=>step(1));
 const calendar=icon(controls,'Choose a date','M5 5h14q2 0 2 2v12q0 2-2 2H5q-2 0-2-2V7q0-2 2-2M7 3v4M17 3v4M3 10h18M7 14h1m3 0h1m3 0h1m-9 3h1m3 0h1',toggle);
 calendar.setAttribute('aria-expanded','false');
 function heading(){
  drawWeek(shown());
  const d=asDay(shown());
  title.replaceChildren();
  const b=button(title,format(d,{weekday:'long'})+', ',toggle);
  make('span',b,'',format(d,{month:'long',day:'numeric',...(shown().slice(0,4)!==todayET().slice(0,4)?{year:'numeric'}:{})}));
  b.setAttribute('aria-expanded','false');
  b.title='Choose a date';
  prev.disabled=!within(offset(d,-1));next.disabled=!within(offset(d,1));
 }
 function step(n){return visit(iso(offset(asDay(shown()),n)))}
 function schedule(){
  return state().groups.flatMap((rows,group)=>rows.map(row=>({
   day:initialDay(row[2],group),row
  })));
 }
 function live(day=date){
  close();request++;selected=null;
  root.classList.remove('browsing');
  page.hidden=true;page.replaceChildren();showDate(day);heading();
 }
 async function visit(day){
  if(!exact(day)||!within(asDay(day))||closing||review.open)return;
  close();closeMenu();
  if(drafts()||failed||deciding){
   const input=main.querySelector('input.task,form:not([hidden]) input');
   if(input){
    input.focus();
    input.setCustomValidity('Finish or cancel this edit before browsing dates.');
    input.reportValidity();input.setCustomValidity('');
   }else announce('Finish the current edit before browsing dates.');
   return;
  }
  if(day>=date){live(day);return}
  const ticket=++request;
  clearMove();
  selected=day;heading();root.classList.add('browsing');
  page.hidden=false;page.textContent='Loading…';
  try {
   await pending;
   if(ticket!==request)return;
   if(failed){live();return}
   const result=await history(day);
   if(ticket===request)render(day,result.entries);
  }catch{
   if(ticket!==request)return;
   page.textContent='Could not read history for this day. ';
   button(page,'Try again',()=>visit(day));
   button(page,'Return to checklist',()=>live());
  }
 }
 function render(day,entries){
  page.replaceChildren();
  const scheduled=schedule().filter(item=>item.day===day).map(item=>item.row);
  const recorded=new Set(entries.map(e=>e.task[4]));
  const nested=new Set(entries.flatMap(e=>(e.task[5]||[]).map(s=>s.id)));
  function row(section,name,done,time,child=false,isBreak=false){
   const line=make('div',section,'pastRow'+(child?' child':''));
   if(isBreak)make('span',line,'breakIcon','☕︎');
   else{
    const box=make('input',line);box.type='checkbox';box.checked=done;box.disabled=true;
    box.setAttribute('aria-label',done?'Done':'Open');
   }
   make('span',line,'',name);
   const stamp=make('small',line);
   if(time)timeLabel(stamp,time,false);
   return line;
  }
  const open=new Map([...lists[0].children].filter(item=>rowDate(item)===day&&!recorded.has(item.dataset.id)&&
   canMoveToDate(item,date)).map(item=>[item.dataset.id,item]));
  function group(name,items,right){
   if(!items.length)return;
   const section=make('section',page);
   make('small',make('h2',section,'',name),'',right);
   items.sort((a,b)=>startMinute(a.task[3])-startMinute(b.task[3]));
   for(const {task:[text,done,,time,id,steps=[],kind],movedTo,timestamp} of items){
    const tag=movedTo?'→ '+label(asDay(movedTo)):clockLabel(time);
    const line=row(section,text,done,tag,false,kind==='break');
    const item=open.get(id);
    if(item){
     const grip=moveHandle(line);
     line.prepend(grip);
     grip.title='Drag to a date or press Enter to move to the saved day';
     grip.setAttribute('aria-label','Move '+text+' to '+shortDate(asDay(date)));
     grip.onpointerdown=e=>beginDrag(e,line,item);
     grip.onclick=e=>{if(e.detail===0)moveToDate(item,date)};
    }
    if(timestamp&&!movedTo)line.title='Completed '+new Date(timestamp).toLocaleTimeString('en-US',{hour:'numeric',minute:'2-digit',timeZone:'America/New_York'})+' ET';
    for(const step of steps)row(section,step.title,step.done,clockLabel(step.time||''),true);
   }
  }
  group('Completed',entries.filter(e=>!e.movedTo&&!nested.has(e.task[4])),label(asDay(day)));
  group('Scheduled',scheduled.filter(task=>!recorded.has(task[4])).map(task=>({task})),label(asDay(day)));
  group('Moved forward',entries.filter(e=>e.movedTo&&!scheduled.some(row=>row[4]===e.task[4])),'');
  if(!page.childElementCount)make('p',page,'emptyDay',day<todayET()?'No history saved for this day.':'Nothing scheduled for this day.');
  const foot=make('div',page,'dayFoot');
  make('span',foot,'',open.size?'Drag an open task to a date · ET':'Read-only history · ET');
  button(foot,date===todayET()?'Back to today':'Back to saved list',()=>live());
 }
 function close(focus=false){
  if(!opener)return;
  picker.hidden=true;opener.setAttribute('aria-expanded','false');
  if(focus)opener.focus({preventScroll:true});
  opener=null;
 }
 function toggle(e){
  const trigger=e.currentTarget;
  if(opener===trigger){close(true);return}
  close();closeMenu();activePicker?.(false);
  opener=trigger;opener.setAttribute('aria-expanded','true');
  monthStart=asDay(shown().slice(0,7)+'-01');
  picker.hidden=false;draw();
 }
 function draw(level='days'){
  const y=monthStart.getUTCFullYear(),m=monthStart.getUTCMonth(),base=Math.floor(y/12)*12;
  const shift=n=>new Date(Date.UTC(y,m+n,1,12));
  function move(delta){
   const value=shift(delta);
   if(within(value)){monthStart=value;draw(level)}
  }
  picker.replaceChildren();
  const top=make('div',picker,'browseTop');
  if(level==='years')button(top,Math.max(1000,base)+' – '+Math.min(9999,base+11),()=>draw('months'));
  else {
   if(level==='days')button(top,format(monthStart,{month:'long'}),()=>draw('months'));
   button(top,y+' ⌄',()=>draw('years'),'jumpYear');
  }
  const amount={days:1,months:12,years:144}[level];
  const unit={days:'month',months:'year',years:'12 years'}[level];
  icon(top,'Previous '+unit,back,()=>move(-amount)).disabled=!within(shift(-amount));
  icon(top,'Next '+unit,forward,()=>move(amount)).disabled=!within(shift(amount));
  const grid=make('div',picker,level==='days'?'month':'periods');
  const bottom=make('div',picker,'browseBottom');
  if(level==='days'){
   for(const name of ['Su','Mo','Tu','We','Th','Fr','Sa'])make('span',grid,'',name);
   const current=todayET();
   const count=Math.ceil((monthStart.getUTCDay()+offset(shift(1),-1).getUTCDate())/7)*7;
   const marked=new Set(schedule().map(item=>item.day));
   for(let i=0;i<count;i++){
    const d=offset(monthStart,i-monthStart.getUTCDay()),key=iso(d);
    const b=button(grid,d.getUTCDate(),()=>visit(key),d.getUTCMonth()!==m?'outside':'');
    b.disabled=!within(d);b.dataset.day=key;b.setAttribute('aria-label',longDay(d));
    b.setAttribute('aria-pressed',String(key===shown()));
    if(key===current)b.classList.add('today');
    if(marked.has(key))b.classList.add('marked');
   }
   const hint=make('span',bottom,'','Has tasks');
   button(bottom,'Jump to year →',()=>draw('years'));
   history(iso(monthStart)).then(({days})=>{
    const saved=new Set(days);
    for(const b of grid.querySelectorAll('button'))if(saved.has(b.dataset.day))b.classList.add('marked');
   }).catch(()=>{hint.textContent='History unavailable'});
  }else{
   for(let i=0;i<12;i++){
    const year=level==='years'?base+i:y;
    const d=new Date(Date.UTC(year,level==='years'?m:i,1,12));
    const b=button(grid,level==='years'?year:format(d,{month:'short'}),()=>{
     monthStart=d;draw(level==='years'?'months':'days');
    });
    b.disabled=!within(d);b.setAttribute('aria-pressed',String(+d===+monthStart));
   }
   if(level==='years'){
    const form=make('form',picker,'typeYear');bottom.before(form);
    const input=make('input',form);
    input.placeholder='Type a year';input.inputMode='numeric';input.maxLength=4;
    input.pattern='[1-9][0-9]{3}';input.required=true;input.setAttribute('aria-label','Type a year');
    make('button',form,'','Go →').type='submit';
    form.onsubmit=e=>{e.preventDefault();monthStart=new Date(Date.UTC(Number(input.value),m,1,12));draw('months')};
   }
   button(bottom,'‹ Calendar',()=>draw());
   button(bottom,'Today',()=>visit(todayET()));
  }
  const rect=opener.getBoundingClientRect();
  picker.style.left=Math.max(8,Math.min(rect.right-picker.offsetWidth,innerWidth-picker.offsetWidth-8))+'px';
  picker.style.top=Math.max(8,Math.min(rect.bottom+6,innerHeight-picker.offsetHeight-8))+'px';
  (picker.querySelector('input')||grid.querySelector('[aria-pressed=true]')||top.firstChild).focus({preventScroll:true});
 }
 function outside(e){if(opener&&!picker.contains(e.target)&&!opener.contains(e.target))close()}
 document.addEventListener('pointerdown',outside,true);
 document.addEventListener('focusin',outside);
 window.addEventListener('resize',()=>close());
 window.addEventListener('scroll',()=>close());
 document.addEventListener('keydown',e=>{
  if(opener&&e.key==='Escape'){e.preventDefault();close(true);return}
  if(opener||e.defaultPrevented||e.metaKey||e.altKey||e.ctrlKey||e.shiftKey||e.target.closest('input,select,textarea,.grip,.popup,dialog,.picker')||activePicker||drag)return;
  if(e.key==='ArrowLeft'||e.key==='ArrowRight'){
   e.preventDefault();step(e.key==='ArrowLeft'?-1:1);
  }
 });
 heading();
 return {live,visit,refresh:()=>selected?visit(selected):live(activeDate()<date?date:activeDate())};
})();
