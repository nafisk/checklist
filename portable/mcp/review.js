// The host supplies display data only. All mutations go through native confirmation.
(()=>{
 make('style',document.head,'',`
  main .add,.list .grip,.list .actions{display:none!important}
  .list .row,.list .row *:disabled{cursor:default}
  footer .reviewTitle{margin:0;flex-wrap:wrap}
 `)
 main.addEventListener('pointerdown',event=>{
  if(event.target.closest('.row'))event.stopPropagation()
 },true)
 main.addEventListener('click',event=>{
  if(event.target.closest('.row')&&!event.target.closest('.fold'))event.stopPropagation()
 },true)
 const footer=document.querySelector('footer')
 const panel=make('div',document.body,'reviewPanel')
 footer.before(panel)
 const controls=make('div',footer,'reviewTitle')
 const undoAdd=make('button',controls,'','Undo addition')
 const refresh=make('button',controls,'','Refresh')
 const calendarLink=make('a',document.querySelector('header'),'calendar','Calendar ↗')
 calendarLink.href='https://calendar.google.com/calendar'
 calendarLink.onclick=event=>{
  event.preventDefault()
  rpc('ui/open-link',{url:calendarLink.href}).catch(()=>statusLine.textContent=calendarLink.href)
 }
 gear.hidden=undoAdd.hidden=refresh.hidden=true
 statusLine.textContent='Connecting to Checklist…'
 let view,busy=false,blocked=true,sequence=0
 const pendingCalls=new Map()
 const send=message=>parent.postMessage({jsonrpc:'2.0',...message},'*')
 function rpc(method,params){
  return new Promise((resolve,reject)=>{
   const id=++sequence
   const timer=setTimeout(()=>{pendingCalls.delete(id);reject(Error())},95000)
   pendingCalls.set(id,message=>{
    clearTimeout(timer)
    if(message.error)reject(Error())
    else resolve(message.result)
   })
   send({id,method,params})
  })
 }
 function lock(){
  undoAdd.disabled=panel.inert=suggested.inert=busy||blocked
  refresh.disabled=busy
 }
 const picks=()=>Array.from(suggested.querySelectorAll('li')).flatMap((row,index)=>
  row.querySelector('input').checked?[{index,slot:row.querySelector('select')?.value||''}]:[])
 function renderPicks(next){
  const drafts=picks().map(({index,slot})=>({item:view.suggestions[index],slot}))
  renderSuggestions({items:next.suggestions})
  if(suggested.hidden)return
  const bar=suggested.querySelector('.suggestionBar')
  bar.querySelector('small')?.remove()
  const add=make('button',bar,'pick')
  const update=()=>{
   const count=picks().length
   add.disabled=!count
   add.textContent=count?'Add '+count:'Add'
  }
  suggested.querySelectorAll('li').forEach((row,index)=>{
   const reason=row.querySelector('.suggestionReason')
   const toggle=make('button',row.querySelector('.suggestionLine'),'more','›')
   reason.hidden=true
   toggle.setAttribute('aria-label','Why suggest '+next.suggestions[index].title+'?')
   toggle.setAttribute('aria-expanded','false')
   toggle.onclick=()=>{
    reason.hidden=!reason.hidden
    toggle.textContent=reason.hidden?'›':'⌄'
    toggle.setAttribute('aria-expanded',String(!reason.hidden))
   }
   const item=next.suggestions[index]
   const draft=drafts.find(({item:i})=>i.day===item.day&&i.title===item.title&&i.kind===item.kind&&i.why===item.why)
   if(!draft)return
   const check=row.querySelector('input'),select=row.querySelector('select')
   if(check.disabled||draft.slot&&!item.slots.includes(draft.slot))return
   check.checked=true
   if(select)select.value=draft.slot
  })
  suggested.onchange=update
  add.onclick=()=>call('add',{choices:picks()})
  update()
 }
 const answers={}
 function renderNotes(next){
  panel.replaceChildren()
  if(next.debrief){
   const note=make('div',panel,next.read?'readNote':'changeNote')
   make('span',note,'',next.read?'Update read':next.debrief)
   const button=make('button',note,'',next.read?'Restore':'×')
   button.setAttribute('aria-label',next.read?'Restore update':'Dismiss update')
   button.onclick=()=>call(next.read?'restore':'dismiss')
  }
  if(!next.questions.length)return
  const bar=make('div',panel,'reviewTitle','Needs your decision')
  const submit=make('button',bar,'','Submit')
  function update(){
   const count=Object.keys(answers).length
   submit.disabled=!count
   submit.textContent=count?'Submit '+count:'Submit'
  }
  next.questions.forEach((question,index)=>{
   const row=make('div',panel,'decision')
   make('span',row,'',question)
   if(next.answers[index]){
    delete answers[index]
    make('small',row,'',next.answers[index]==='yes'?'Recorded yes':'Skipped')
    return
   }
   for(const value of ['yes','skip']){
    const option=make('button',row,'',value==='yes'?'Yes':'Skip')
    option.setAttribute('aria-pressed',String(answers[index]===value))
    option.onclick=()=>{
     if(answers[index]===value)delete answers[index]
     else answers[index]=value
     for(const b of row.querySelectorAll('button'))b.setAttribute('aria-pressed',String(b===option&&answers[index]===value))
     update()
    }
   }
  })
  make('small',panel,'reviewCoverage','Answers stay in Checklist. No messages or calendar changes.')
  submit.onclick=()=>call('answer',{answers:{...answers}})
  update()
 }
 function render(next){
  Object.assign(data,{calendarRows:[],easternMinutes:{}},next)
  setDay(next.date)
  loadRows(data.groups)
  updateDay()
  selectPreview(selectedDate||next.date)
  // The schedule is a snapshot. Only review controls can write.
  for(const field of main.querySelectorAll('.list input,.list button:not(.fold)'))field.disabled=true
  for(const field of main.querySelectorAll('.list .setTime'))field.textContent='Flexible'
  renderPicks(next)
  renderNotes(next)
  undoAdd.hidden=!next.canUndo
  refresh.hidden=false
  view=next
 }
 async function call(action,fields={}){
  if(!view||busy||(blocked&&action!=='refresh'))return
  const write=action!=='refresh'
  busy=true;lock()
  statusLine.textContent=write?'Confirm on your Mac…':'Refreshing…'
  const {questions,debrief,scope,token}=view
  try{
   const result=await rpc('tools/call',{name:'review_'+action,
    arguments:{questions,debrief,scope,...(write?{token}:{}),...fields}})
   if(result.isError)throw Error(result.content?.[0]?.text)
   const next=result.structuredContent
   if(next?.cancelled){statusLine.textContent='Cancelled. Nothing changed.';return}
   if(!next||next.scope!==scope||!next.token||write&&next.token===token)throw Error()
   render(next)
   blocked=false
   if(!write)statusLine.textContent='Saved list · Edit tasks in Checklist'
   else if(action==='add'||action==='undo'){
    statusLine.textContent=(action==='undo'?'Undone':'Saved')+(next.widgetRequested?' · Widget refresh requested':' · Open Checklist to refresh widget')
   }else statusLine.textContent='Recorded on this Mac'
  }catch(error){
   blocked=true
   statusLine.textContent=error.message||'Unconfirmed. Refresh before retrying.'
  }finally{busy=false;lock()}
 }
 refresh.onclick=()=>call('refresh')
 undoAdd.onclick=()=>call('undo')
 window.addEventListener('message',event=>{
  const msg=event.data
  if(event.source!==parent||msg?.jsonrpc!=='2.0')return
  if(msg.method==='ui/resource-teardown'){send({id:msg.id,result:{}});return}
  if(msg.method==='ui/notifications/tool-result'&&!view){
   const initial=msg.params?.structuredContent
   if(!initial?.scope){statusLine.textContent='Review unavailable. Open Checklist on your Mac.';return}
   render(initial)
   call('refresh')
   return
  }
  if(!msg.method&&pendingCalls.has(msg.id)){
   pendingCalls.get(msg.id)(msg)
   pendingCalls.delete(msg.id)
  }
 })
 document.addEventListener('visibilitychange',()=>{if(!document.hidden&&view)call('refresh')})
 rpc('ui/initialize',{appInfo:{name:'Checklist',version:'2.19.0'},appCapabilities:{},protocolVersion:'2026-01-26'}).then(()=>{
  send({method:'ui/notifications/initialized',params:{}})
  new ResizeObserver(()=>send({method:'ui/notifications/size-changed',params:{height:Math.ceil(document.body.getBoundingClientRect().height)+16}})).observe(document.body)
 }).catch(()=>{statusLine.textContent='Open this review in an MCP Apps host or approve in Checklist.'})
})()
