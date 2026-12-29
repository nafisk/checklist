window.liveTest=new Promise((resolve,reject)=>{
 const {initial,batch,current,answered,hidden,picks}=window.reviewPayload
 const send=message=>window.postMessage({jsonrpc:'2.0',...message},'*')
 const get=s=>document.querySelector(s)
 const check=(condition,msg)=>{if(!condition)throw Error(msg)}
 window.onerror=message=>reject(Error(message))
 let step=0
 function reply(id,view,after){
  const observer=new MutationObserver(()=>{
   if(get('footer .reviewTitle button:last-child')?.disabled)return
   observer.disconnect()
   try{after()}catch(e){reject(e)}
  })
  observer.observe(document.body,{subtree:true,attributes:true,childList:true})
  if(view)send({id,result:{structuredContent:view}})
  else send({id,error:{message:'Connection lost'}})
 }
 window.addEventListener('message',({data:{id,method,params}})=>{
  if(method==='ui/initialize')send({id,result:{}})
  if(method==='ui/notifications/initialized'){
   send({method:'ui/notifications/tool-result',params:{structuredContent:initial}})
  }
  if(method!=='tools/call')return
  const args=params.arguments
  const refresh=()=>get('footer .reviewTitle button:last-child').click()
  check(args.scope===initial.scope,'wrong scope')
  switch(step++){
   case 0:
    check(params.name==='review_refresh','initial refresh')
    reply(id,initial,()=>{
     check(document.documentElement.scrollWidth<=innerWidth,'review overflow')
     const rows=document.querySelectorAll('.suggestionLine')
     rows[0].querySelector('input').click()
     rows[1].querySelector('input').click()
     rows[1].querySelector('select').selectedIndex=1
     check(get('.pick').textContent==='Add 2','selection count')
     get('.pick').click()
    })
    break
   case 1:
    check(params.name==='review_add'&&args.token===initial.token,'add fresh batch')
    check(args.choices.every(({slot,index},i)=>slot===picks[i].slot&&index===picks[i].index)&&args.choices.length===2,'wrong batch')
    reply(id,{...batch,widgetRequested:true},()=>{
     check(get('#status').textContent.includes('Saved')&&get('.today .row'),'saved row')
     get('footer .reviewTitle button').click()
    })
    break
   case 2:
    check(params.name==='review_undo'&&args.token===batch.token,'undo')
    reply(id,null,()=>{
     check(get('.suggested').inert&&get('#status').textContent.includes('Unconfirmed'),'unsafe retry')
     refresh()
    })
    break
   case 3:
    check(params.name==='review_refresh','read after lost reply')
    reply(id,current,()=>{
     check(get('.today .row input').disabled&&get('.today .row input').checked&&get('footer .reviewTitle button').hidden,'lost widget edit')
     get('.decision button').click()
     get('.reviewPanel .reviewTitle button').click()
    })
    break
   case 4:
    check(params.name==='review_answer'&&JSON.stringify(args.answers)==='{"0":"yes"}','partial submission')
    reply(id,answered,()=>get('.changeNote button').click())
    break
   case 5:
    check(params.name==='review_dismiss','dismiss')
    reply(id,hidden,()=>{
     check(get('.readNote')&&get('.decision button')&&get('.decision small'),'decision lost')
     check(document.documentElement.scrollWidth<=innerWidth,'saved list overflow')
     resolve(true)
    })
    break
   default:reject(Error('unexpected call'))
  }
 })
})
