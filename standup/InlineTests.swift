import AppKit
import WebKit

// Exercise the agent's HTML without a native save bridge or access to a live list.
@MainActor
final class InlineTests: NSObject, WKNavigationDelegate {
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 720, height: 785))
    let folder = URL(fileURLWithPath: CommandLine.arguments[1])

    func run() throws {
        web.navigationDelegate = self
        let fixture = #"""
        {"date":"2026-12-21","previewDate":"2026-12-21","groups":[
          [["Send the weekly notes",true,"Sun","5 PM"]],
          [["Review the project timeline",false,"Mon","12:30 PM",[{"title":"Check milestones","done":true},{"title":"Share dates","done":false}]],["Book a bike tune-up",false,"",""]],
          [["Pick up groceries",false,"Wed","6 PM"],["Team check-in",false,"Tue","10 AM"],
           ["Return the library books",false,"2026-12-22",""],["Call the bike shop",false,"Fri","2 PM"],
           ["Plan the next workshop",false,"2026-12-29","11 AM"]]],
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
        let script = """
        await checklistHost.setLayout('double');
        if(getComputedStyle(document.querySelector('main')).columnCount!=='2')throw Error('Two columns');
        await checklistHost.setLayout('single');
        if(getComputedStyle(document.querySelector('main')).columnCount==='2')throw Error('Single column');
        const sections=[...document.querySelectorAll('section:not([hidden])')];
        const labels=sections.map(s=>s.querySelector('h2').firstChild.textContent);
        if(labels.join()!=='Today · Monday,Tuesday,Wednesday,Friday,Tuesday,Yesterday')throw Error(labels.join());
        if(sections[1].querySelectorAll('.row').length!==2||sections[4].querySelector('small').textContent!=='Dec 29')throw Error('Date groups');
        if(document.querySelectorAll('.suggestionItems li .suggestionReason').length!==2)throw Error('Bullet grouping');
        if(getComputedStyle(document.querySelector('.suggestionItems li'),'::before').content==='none')throw Error('Missing preview bullet');
        if(parseFloat(getComputedStyle(document.querySelector('header')).borderBottomWidth)!==0)throw Error('Extra rule');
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
        return document.querySelectorAll('.list .row').length===8;
        """
        webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { result in
            guard (try? result.get() as? Bool) == true else { print(result); exit(1) }
            webView.takeSnapshot(with: nil) { image, error in
                guard let tiff = image?.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
                      let png = bitmap.representation(using: .png, properties: [:]) else { exit(1) }
                do { try png.write(to: self.folder.appendingPathComponent("inline.png")) }
                catch { print(error); exit(1) }
                print("PASS: inline weekday groups, bullet list, single dividers and dated capture")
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
