"""Synthetic review for a browser smoke test. No user data or app launch."""
import json
from pathlib import Path
import sys
sys.path.insert(0, str(Path(__file__).resolve().parent))
from compact import compact

page = (Path(__file__).resolve().parents[2] / 'assets/standup.html').read_text()
sample = dict(date='2026-12-25',previewDate='2026-12-25',
              groups=[[],[['Confirm the reservation',False,'Fri','9 AM']],[]],
              suggestions=[dict(day='2026-12-26',title='Send the agenda',why='Review tomorrow',slots=['09:30-09:45','14:00-14:15']),
                           dict(day='2026-12-25',title='Walk',kind='break',why='Free slot',slots=['09:45-10:00']),
                           dict(day='2026-12-25',title='Stretch',kind='break',why='No room',slots=[])])
page = page.replace('{"date":null,"groups":[[],[],[]]}',json.dumps(sample))
notes = """<aside>Pending review<br>Change · New start time
Decision · Use the later slot?
Update · Draft ready<br><a href="https://example.org">Schedule</a><br>8 AM · All checked</aside>"""
result = compact(page.replace('</body>', notes + '</body>'))
try:
    compact(result)
except ValueError:
    pass
else:
    raise AssertionError('Repeated overlay')
print(result.replace('</body>', """<script>
(()=>{
 const get=s=>document.querySelector(s)
 const expect=(ok,msg)=>{if(!ok)throw Error(msg)}
 expect(get('header .calendar').href==='https://calendar.google.com/calendar','calendar')
 expect(get('.reviewCoverage').textContent==='Pending review','notice')
 expect(get('.reviewExtras a').textContent==='Schedule','links')
 get('.changeNote button').click()
 expect(get('.readNote') && get('.decision'),'dismiss')
 get('.readNote button').click()
 expect(get('.changeNote'),'restore')
 get('.decision button').click()
 get('.reviewTitle button').click()
 expect(get('.reviewTitle').parentElement.querySelector('.reviewDraft').textContent.includes('Yes · Use the later slot?'),'reply')
 const time=get('.suggestionLine select')
 time.selectedIndex=1
 expect(document.querySelectorAll('.suggestionLine')[2].querySelector('input').disabled,'no break slot')
 get('.suggestionLine input').click()
 const pause=document.querySelectorAll('.suggestionLine')[1]
 expect(pause.querySelector('select').options.length===1,'break requires a range')
 pause.querySelector('input').click()
 get('.suggestionBar .pick').click()
 expect(get('.suggested .reviewDraft').textContent.includes('Review break · Walk'),'break draft')
 expect(get('.suggested .reviewDraft').textContent.includes('Send the agenda · 2026-12-26 · 14:00-14:15'),'suggestion')
 time.selectedIndex=0
 time.dispatchEvent(new Event('change',{bubbles:true}))
 expect(!get('.suggested .reviewDraft').textContent,'stale draft')
 expect(document.querySelectorAll('.list .row').length===1,'unchanged saved rows')
 expect(document.documentElement.scrollWidth<=innerWidth,'overflow')
 window.compactPassed=true
})()
</script></body>"""))
