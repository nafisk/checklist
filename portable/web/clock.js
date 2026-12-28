// Shared by the browser and the self-contained Mac HTML. Keep original strings for edits.
function clockMinutes(raw){
 const parts=raw.trim().toUpperCase().split(/\s*[-–—]\s*/);
 if(parts.length>2)return null;
 const parsed=parts.map(s=>s.match(/^(\d{1,2})(?::([0-5]\d))?\s*(AM|PM)?$/));
 if(parsed.some(p=>!p))return null;
 const values=parsed.map((p,i)=>{
  const h=+p[1],m=+(p[2]||0),suffix=p[3]||(!i&&parsed[1]?.[3]);
  if(suffix){
   if(h<1||h>12)return null;
   return (h%12+(suffix==='PM'?12:0))*60+m;
  }
  return p[2]&&h<24?h*60+m:null;
 });
 if(values.includes(null))return null;
 if(!parsed[0][3]&&parsed[1]?.[3]&&values[0]>values[1])values[0]=(values[0]+720)%1440;
 return values;
}
function startMinute(raw){
 return clockMinutes(raw)?.[0]??1440;
}
// Calendar arithmetic uses noon UTC and treats dates as local calendar days, not instants.
const iso=d=>d.toISOString().slice(0,10);
const offset=(d,n)=>new Date(+d+86400000*n);
const asDay=s=>new Date(s+'T12:00:00Z');
const exact=s=>/^\d{4}-\d\d-\d\d$/.test(s)&&Number.isFinite(+asDay(s));
function agendaDay(s,group,date){
 if(exact(s))return s;
 const start=asDay(date);
 const wd=['sun','mon','tue','wed','thu','fri','sat'].indexOf(s.slice(0,3).toLowerCase());
 if(wd>=0){
  const delta=(wd-start.getUTCDay()+7)%7;
  return iso(offset(start,group===0?delta-7:delta||(group===2?7:0)));
 }
 return group===0?iso(offset(start,-1)):group===1?date:'';
}
function clockLabel(raw){
 const values=clockMinutes(raw);
 if(!values)return raw;
 return values.map(v=>String(Math.floor(v/60)%12||12).padStart(2,'0')+':'+String(v%60).padStart(2,'0')+(v<720?' AM':' PM')).join('–');
}
function calendarURL(raw){
 if(typeof raw!=='string'||raw.length>2048||/[#\x00-\x1f\x7f]/.test(raw))return null;
 const match=raw.match(/^https:\/\/(?:calendar|www)\.google\.com\/calendar\/(?:u\/\d+\/)?(event|r\/eventedit\/[^?]+)(?:\?(.*))?$/);
 if(!match)return null;
 const edit=match[1]!=='event';
 const ids=edit?[match[1].slice(12)]:(match[2]||'').split('&').filter(k=>k.startsWith('eid=')).map(k=>k.slice(4));
 if(ids.length!==1||!/^[A-Za-z0-9_+-]+(?:=|%3[Dd]){0,2}$/.test(ids[0]))return null;
 return 'https://calendar.google.com/calendar/'+(edit?'r/eventedit/':'event?eid=')+ids[0];
}
function eventLabel(raw,event,local,taskDay){
 if(event?.cancelled)return 'Canceled';
 if(event && (event.day!==taskDay || clockLabel(typeof event.time==='string'?event.time:'')!==clockLabel(raw)))
  return (raw?clockLabel(raw)+' · ':'')+'Check event';
 if(local&&Number.isInteger(event?.start)&&event.start>=0&&event.start<=4102444800){
  const eastern=new Intl.DateTimeFormat('sv-SE',{timeZone:'America/New_York'}).format(new Date(event.start*1000));
  if(eastern!==event.day)return clockLabel(raw);
  const hasEnd=Number.isInteger(event.end)&&event.end>event.start&&event.end<=event.start+86400;
  const fmt=new Intl.DateTimeFormat('en-US',{hour:'2-digit',minute:'2-digit',hour12:true});
  const label=t=>fmt.format(new Date(t*1000)).replace(/\s+/g,' ');
  const zone=new Intl.DateTimeFormat('en-US',{timeZoneName:'short'}).formatToParts(new Date(event.start*1000)).find(x=>x.type==='timeZoneName').value;
  const day=new Intl.DateTimeFormat('sv-SE').format(new Date(event.start*1000));
  return (day===event.day?'':day.slice(5)+' ')+label(event.start)+ (hasEnd?'–'+label(event.end):'')+' '+zone;
 }
 return clockLabel(raw);
}
function rangeError(from,until,isBreak){
 if(!from&&(until||isBreak))return 'Choose a start time.';
 if(isBreak&&!until)return 'Choose an end time for the break.';
 return until&&until<=from?'End must be after start.':'';
}
function refreshTimeField(input){
 input.classList.toggle('emptyTime',!input.value&&!input.validity.badInput);
}
