import AppKit
import WebKit

// Exercise the agent's HTML without a native save bridge or access to a live list.
@MainActor
final class InlineTests: NSObject, WKNavigationDelegate {
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 720, height: 785))
    let folder = URL(fileURLWithPath: CommandLine.arguments[1])

    let compactWidth = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2]) : nil

    let live = CommandLine.arguments.last == "live"

    func run() throws {
        web.navigationDelegate = self
        if let compactWidth {
            web.frame.size.width = CGFloat(compactWidth)
            web.loadHTMLString(try String(contentsOf: folder.appendingPathComponent(live ? "live.html" : "compact.html"), encoding: .utf8), baseURL: nil)
            return
        }
        let fixture = #"""
        {"date":"2026-12-21","previewDate":"2026-12-21","groups":[
          [["Send the weekly notes",true,"Sun","5 PM"],["Return a call",false,"Sun","09:00-09:30"]],
          [["Review the project timeline",false,"Mon","12:30 PM",[{"title":"Check milestones","done":true,"time":"12:30-12:45"},{"title":"Share dates","done":false}]],["Book a bike tune-up",false,"",""]],
          [["Pick up groceries",false,"Wed","6 PM"],["Team check-in",false,"Tue","10 AM"],
           ["Return the library books",false,"2026-12-22",""],["Call the bike shop",false,"Fri","2 PM"],
           ["Plan the next workshop",false,"2026-12-29","11 AM"]]],
         "calendarRows":["1/0"],
         "suggestions":[
          {"title":"Check the tickets","why":"The reservation expires this evening.","day":"2026-12-21","slots":["09:00-09:10"]},
          {"title":"Draft the agenda","why":"The team meets tomorrow morning.","day":"2026-12-21","slots":["15:15-15:30"]}]}
        """#
        let source = try String(contentsOfFile: "../assets/standup.html", encoding: .utf8)
        let html = source.replacingOccurrences(of: #"{"date":null,"groups":[[],[],[]]}"#, with: fixture)
                         .replacingOccurrences(of: #"data-mode="System""#, with: #"data-mode="Graphite""#)
        web.loadHTMLString(html, baseURL: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let script = live ? "return await window.liveTest" : compactWidth != nil ? "return window.compactPassed === true" : """
        if(layoutPicker.value!=='grouped')throw Error('Brief must start grouped');
        if(!document.querySelector('.today [data-band="Afternoon"]'))throw Error('Grouped view');
        await checklistHost.setLayout('single');
        const positions=[...document.querySelectorAll('.today .list>.row')].map(r=>r.getBoundingClientRect());
        if(document.querySelector('.today [data-band=Afternoon]')||positions.length!==2||
           positions[0].left!==positions[1].left||positions[0].bottom>positions[1].top)throw Error('Single column');
        const sections=[...document.querySelectorAll('section:not([hidden])')];
        const labels=sections.map(s=>s.querySelector('h2').firstChild.textContent);
        if(labels.join()!=='Today · Monday,Tuesday,Wednesday,Friday,Tuesday,Yesterday')throw Error(labels.join());
        if(sections[1].querySelectorAll('.row').length!==2||sections[4].querySelector('small').textContent!=='Dec 29')throw Error('Date groups');
        if(document.querySelectorAll('.suggestionItems li .suggestionReason').length!==2)throw Error('Bullet grouping');
        if(getComputedStyle(document.querySelector('.suggestionItems li'),'::before').content==='none')throw Error('Missing preview bullet');
        if(parseFloat(getComputedStyle(document.querySelector('header')).borderBottomWidth)!==0)throw Error('Extra rule');
        const week=document.querySelector('#week');
        if(week.children.length!==8||sections[1].offsetWidth)throw Error('Single day');
        week.children[1].click();
        if(!sections[1].offsetWidth||sections[0].offsetWidth)throw Error('Preview selection');
        week.children[0].click();
        document.querySelector('#otherDates').click();
        for(const section of sections){
          const add=section.querySelector('.add'), date=section.querySelector('small');
          if(add.getBoundingClientRect().left<date.getBoundingClientRect().right)throw Error('Capture position');
        }
        const steps=sections[0].querySelectorAll('.checkpoint');
        if(steps.length!==2||!steps[0].querySelector('input').checked)throw Error('Missing checkpoints');
        const parent=sections[0].querySelector('.taskLine input[type=checkbox]');
        const [first,last]=[...steps].map(step=>step.querySelector('input'));
        last.click();
        if(!parent.checked)throw Error('Final checkpoint must complete parent');
        parent.click();
        if(first.checked||last.checked)throw Error('Parent must clear its checkpoints');
        parent.click();
        last.click();
        if(parent.checked||!first.checked)throw Error('Reopening one checkpoint must preserve the other');
        if(!parent.indeterminate)throw Error('Missing mixed state');
        function drag(from,to,position=0.5,inset=70){
          const handle=from.querySelector('.grip'),origin=handle.getBoundingClientRect(),r=to.getBoundingClientRect();
          for(const type of ['pointerdown','pointermove','pointerup']){
            const start=type==='pointerdown';
            handle.dispatchEvent(new PointerEvent(type,{pointerId:9,pointerType:'mouse',bubbles:true,button:0,
              clientX:start?origin.left+7:r.left+inset,clientY:start?origin.top+7:r.top+r.height*position}));
          }
        }
        const [firstTask,otherTask]=sections[0].querySelectorAll('.row');
        if(!firstTask.querySelector('.when.linked')||!firstTask.querySelector('.eventLink:disabled'))throw Error('Private calendar hint');
        const habit=otherTask.querySelector('.markHabit');
        habit.click();
        if(!otherTask.querySelector('.taskLine.habit')||!savedRow(otherTask)[0].endsWith(' #habit'))throw Error('Mark habit');
        habit.click();
        if(savedRow(otherTask)[0]!=='Book a bike tune-up')throw Error('Remove habit');
        const reverse=()=>document.querySelector('#moveNote button').click();
        const dayButton=key=>week.querySelector('[data-key="'+key+'"]');
        const toDay=(task,key)=>drag(task,dayButton(key),.5,dayButton(key).offsetWidth/2);
        const beforeDrop=JSON.stringify(state());
        prevWeek.click();
        if(!dayButton('2026-12-14')||!dayButton(date)||!sections[0].offsetWidth)throw Error('Previous week lost the source list');
        dayButton('2026-12-20').click();
        if(!sections[5].offsetWidth||!sections[5].textContent.includes('weekly notes'))throw Error('Earlier saved task missing');
        const [closed,carry]=sections[5].querySelectorAll('.row');
        toDay(closed,date);
        if(JSON.stringify(state())!==beforeDrop)throw Error('Completed history moved');
        toDay(carry,date);
        if(activeDate()!==date||!sections[0].contains(carry)||savedRow(carry)[3]!=='09:00-09:30')throw Error('Carry open task from yesterday');
        reverse();
        if(activeDate()!=='2026-12-20'||JSON.stringify(state())!==beforeDrop)throw Error('Undo carry from yesterday');
        dayButton(date).click();
        nextWeek.click();
        toDay(otherTask,date);
        if(JSON.stringify(state())!==beforeDrop||!moveNote.hidden)throw Error('Same-day drop changed the list');
        toDay(otherTask,'2026-12-28');
        if(!dayLists.get('2026-12-28')?.contains(otherTask)||!otherTask.querySelector('.when.setTime'))throw Error('Flexible week drop');
        dayButton('2026-12-28').click();
        nextWeek.click();
        toDay(otherTask,'2026-12-31');
        if(otherTask.dataset.band!=='Flexible'||!dayLists.get('2026-12-31')?.contains(otherTask))throw Error('Monday to Thursday');
        moveNote.querySelector('button:last-child').click();
        if(!otherTask.offsetWidth||activeDate()!=='2026-12-31')throw Error('View moved task');
        reverse();
        if(activeDate()!=='2026-12-28'||!otherTask.offsetWidth)throw Error('Undo date move');
        prevWeek.click();
        toDay(otherTask,date);
        dayButton(date).click();
        toDay(firstTask,'2026-12-24');
        if(!dayLists.get('2026-12-24')?.contains(firstTask)||firstTask.querySelector('.when').dataset.raw!=='12:30 PM'||
           !firstTask.contains(steps[0])||!firstTask.querySelector('.when.linked'))throw Error('Dropped task lost time, link or checkpoints');
        reverse();
        if(firstTask.parentElement!==sections[0].querySelector('.list')||firstTask.querySelector('.day').dataset.value!=='Mon')throw Error('Undo original weekday');
        drag(otherTask,firstTask.querySelector('.taskLine'),.05);
        if(document.querySelector('.picker input[type=time]')?.value!=='12:15')throw Error('Proposed drop time');
        [...document.querySelectorAll('.picker .foot button')].find(b=>b.textContent==='Cancel').click();
        if(otherTask.querySelector('.when').textContent!=='Set time'||otherTask.querySelector('.when').dataset.raw!=='')throw Error('Cancelled time edit');
        for(const step of steps){
          const check=step.querySelector('input[type=checkbox]'),x=check.getBoundingClientRect().left;
          step.querySelector('.stepTitle').click();
          if(check.getBoundingClientRect().left!==x)throw Error('Editing shifted the checkpoint');
          step.querySelector('.task').dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
        }
        firstTask.querySelector('.addStep').click();
        const draft=firstTask.querySelector('.checkpoint .task');
        if(draft.closest('.checkpoint').querySelector('input[type=checkbox]').getBoundingClientRect().left!==last.getBoundingClientRect().left)
          throw Error('New checkpoint shifted its checkbox');
        draft.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
        drag(steps[1],steps[0],.2,7);
        if(firstTask.querySelector('.checkpoint')!==steps[1])throw Error('Reorder checkpoints');
        reverse();
        drag(steps[1],otherTask.querySelector('.taskLine'),.5,7);
        const moved=otherTask.querySelector('.checkpoint');
        if(!moved||moved.dataset.id!==steps[1].dataset.id||!parent.checked||parent.indeterminate)throw Error('Transfer step');
        reverse();
        if(!parent.indeterminate||!steps[1].isConnected)throw Error('Undo transfer');
        drag(steps[1],document.querySelector('.suggested'));
        if(!steps[1].isConnected||!document.querySelector('#moveNote').hidden)throw Error('Invalid drop should cancel');
        drag(steps[1],otherTask.querySelector('.taskLine'),.95,8);
        if(steps[1].isConnected||sections[0].querySelector('.row:last-child .name').textContent!=='Share dates')throw Error('Drag out');
        reverse();
        const key=key=>steps[0].querySelector('.grip').dispatchEvent(new KeyboardEvent('keydown',{key,bubbles:true}));
        key('ArrowDown');
        if(firstTask.querySelector('.checkpoint')!==steps[1])throw Error('Reorder by keyboard');
        reverse();key('ArrowLeft');
        if(steps[0].isConnected)throw Error('Promote by keyboard');
        reverse();
        document.querySelector('#otherDates').click();
        week.children[1].click();
        const section=sections[1], form=section.querySelector('form');
        const [destination,source]=section.querySelectorAll('.row');
        const grip=source.querySelector('.grip'), rect=destination.querySelector('.taskLine').getBoundingClientRect();
        function pointer(type,y){
          grip.dispatchEvent(new PointerEvent(type,{pointerId:7,pointerType:'mouse',bubbles:true,button:0,clientX:rect.left+90,clientY:y}));
        }
        const middle=rect.top+rect.height/2;
        pointer('pointerdown',rect.bottom+12);
        pointer('pointermove',rect.top+1);
        if(document.querySelector('#marker').hidden)throw Error('Reorder marker');
        pointer('pointermove',middle);
        if(!destination.classList.contains('dropTarget'))throw Error('Highlight task under pointer');
        pointer('pointerup',middle);
        if(source.isConnected||!destination.querySelector('.checkpoint'))throw Error('Drop to nest');
        document.querySelector('#moveNote button').click();
        if(!source.isConnected||destination.querySelector('.checkpoint'))throw Error('Undo nesting');
        pointer('pointerdown',rect.bottom+12);
        pointer('pointermove',middle);pointer('pointerup',middle);
        destination.querySelector('.checkpoint .more').click();
        document.querySelector('.popup:not([hidden]) .promote').click();
        if(destination.querySelector('.checkpoint')||section.querySelectorAll('.row').length!==2)throw Error('Promote');
        if(destination.querySelector('.when').textContent!=='10:00 AM')throw Error('Clock label');
        section.querySelector('.add').click();
        form.querySelector('input').value='Temporary';
        form.requestSubmit();
        const entry=section.querySelector('.row:last-child');
        if(entry.querySelector('.day').dataset.value!=='2026-12-22')throw Error('Wrong capture date');
        entry.querySelector('.remove').click();
        document.querySelector('#undo').hidden=true;
        document.activeElement.blur();
        week.children[0].click();
        const today=sections[0], capture=today.querySelector('form');
        today.querySelector('.add').click();
        const [name,start,end]=capture.querySelectorAll('input');
        capture.querySelector('select').value='break';
        start.value='12:45';end.value='12:30';capture.requestSubmit();
        if(capture.hidden||capture.querySelector('.entryError').hidden)throw Error('Backwards break accepted');
        end.value='13:00';
        for(const field of [start,end])field.dispatchEvent(new Event('input',{bubbles:true}));
        if(capture.querySelector('.emptyTime'))throw Error('Entered time hidden');
        capture.requestSubmit();
        if(capture.querySelectorAll('.emptyTime').length!==2)throw Error('Time fields not reset');
        const pause=today.querySelector('.breakRow');
        toDay(pause,'2026-12-24');
        if(!dayLists.get('2026-12-24')?.contains(pause)||!pause.classList.contains('breakRow'))throw Error('Break not moved');
        reverse();
        if(!pause||pause.querySelector('input,.addStep,.upNext')||pause.querySelector('.when').textContent!=='12:45 PM–01:00 PM')throw Error('Break controls');
        pause.querySelector('.when').click();
        const picker=document.querySelector('.picker'), finish=picker.querySelectorAll('input[type=time]')[1];
        finish.value='';finish.oninput();
        if(!picker.querySelector('.apply').disabled)throw Error('Missing end accepted');
        finish.value='13:05';finish.oninput();picker.querySelector('.apply').click();
        if(!pause.querySelector('.when').textContent.endsWith('01:05 PM'))throw Error('Break resize');
        today.querySelector('.add').click();
        name.value='Draft the agenda';start.value='13:10';end.value='14:00';capture.requestSubmit();
        if(today.querySelector('.row:last-child .when').textContent!=='01:10 PM–02:00 PM'||today.querySelectorAll('.breakRow').length!==1)throw Error('Timed task');
        await checklistHost.setLayout('grouped');
        return today.querySelector('.row:last-child').textContent.includes('Draft the agenda') &&
            document.querySelectorAll('.list .row').length===11;
        """
        webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { result in
            guard (try? result.get() as? Bool) == true else { print(result); exit(1) }
            if let width = self.compactWidth { print(self.live ? "PASS connected review at" : "PASS compact review at", width); exit(0) }
            webView.takeSnapshot(with: nil) { image, error in
                guard let tiff = image?.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
                      let png = bitmap.representation(using: .png, properties: [:]) else { exit(1) }
                do { try png.write(to: self.folder.appendingPathComponent("inline.png")) }
                catch { print(error); exit(1) }
                print("PASS: date strip navigation, flexible and timed drops, undo, checkpoint drag, reorder, reparent, promote, Undo, invalid drops, keyboard, bullets and dated capture")
                exit(0)
            }
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let test = InlineTests()
try test.run()
DispatchQueue.main.asyncAfter(deadline: .now()+20) { exit(1) }
app.run()
