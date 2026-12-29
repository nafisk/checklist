import AppKit
import WebKit

@MainActor
final class BrowserTest: NSObject, WKNavigationDelegate {
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 810, height: 720))
    func run() {
        if CommandLine.arguments.contains("--narrow") { web.frame.size.width = 390 }
        web.navigationDelegate = self
        let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("web")
        web.loadFileURL(folder.appendingPathComponent("index.html"), allowingReadAccessTo: folder)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let script = """
        const date = Checklist.today();
        const item = {id:'x',title:'Review project notes',done:false,day:date,time:''};
        item.event={url:'https://calendar.google.com/calendar/event?eid=example',time:'14:00',day:date};
        item.time='14:00';
        const literal = {...item, id:'y', event:{url:'https://example.com'}, title:'Check the <b>Example</b> tag'};
        const future = [['Later day','2027-04-05','7 AM'],['Flexible','2027-04-04',''],
            ['Afternoon','2027-04-04','1 PM'],['Morning','2027-04-04','09:00-09:30'],['Undated','','6 AM']]
            .map(([title,day,time])=>({title,day,time,id:title,done:false}));
        list = Checklist.load({version:1,baseRevision:1,baseDigest:'abc',selectionID:'demo',
            savedDate:date,date,groups:[[],[item,literal],future]});
        render();
        const groups = document.querySelector('#groups');
        if(calendarURL('https://calendar.google.com/calendar/event?action=VIEW&eid=example&ctz=America/New_York&tok=dummy')!==item.event.url)throw Error('Unsafe event');
        if(!eventLabel(item.time,{...item.event,day:'2026-12-19',start:1797706800,end:1797708600},true,'2026-12-19').includes('–'))throw Error('Missing device time');
        const order=[...groups.querySelectorAll('.line label')].slice(2).map(label=>label.childNodes[1].textContent);
        if(order.join()!=='Morning,Afternoon,Flexible,Later day,Undated'||list.rows[2][0].title!=='Later day')
            throw Error('Expected display-only date and time ordering');
        const linked = list.rows[1][0];
        list.base.groups[1][0].time=linked.time=linked.event.time='';
        render();
        if(!groups.querySelector('a').getAttribute('aria-label').includes(item.title))throw Error('Unnamed link');
        const pickerTime=groups.querySelector('input[type=time]');
        pickerTime.value='09:30';pickerTime.onchange();
        const scheduled=Checklist.proposal(list).changes[0];
        if(scheduled.op!=='set'||scheduled.id!==item.id||scheduled.time!=='09:30'||scheduled.event)throw Error('Schedule wrong row');
        list.base.groups[1][0].time=linked.time=linked.event.time='14:00';
        if(eventLabel(item.time,{...item.event,start:1e30},true,date)!=='02:00 PM')throw Error('Invalid start');
        const event={...item.event,day:'2026-12-19',start:1797706800};
        const local=end=>eventLabel(item.time,{...event,end},true,event.day);
        if(!local(event.start+900).includes('–') || local(1e30)!==local())throw Error('Invalid end');
        note('Keep this message');
        const picker=document.querySelector('#theme');
        picker.value='Midnight';picker.onchange();
        if(document.querySelector('#note').textContent!=='Keep this message')throw Error('Lost note');
        if(document.documentElement.dataset.theme!=='Midnight'||groups.querySelectorAll('a').length!==1||
           groups.querySelector('.linked time').textContent!=='02:00 PM')throw Error('Bad theme or calendar link');
        if (groups.querySelector('b') || !groups.textContent.includes(literal.title)) throw Error('Expected literal text');
        [...groups.querySelectorAll('label')].find(e=>e.textContent.includes(item.title)).querySelector('input').click();
        document.querySelector('#title').value='Groceries';
        document.querySelector('form').requestSubmit();
        document.querySelector('#kind').value='break';
        document.querySelector('#start').value='12:40';
        document.querySelector('#end').value='13:00';
        document.querySelector('form').requestSubmit();
        const range = groups.querySelector('.pause').closest('.line').querySelector('time');
        const single = groups.querySelector('.linked time');
        if(range.offsetLeft!==single.offsetLeft||range.offsetHeight!==single.offsetHeight)
            throw Error('Single times and short ranges must share a column and fit on one line');
        let draft = Checklist.proposal(list);
        return draft.changes.length===3 && draft.changes[2].kind==='break' &&
            draft.changes[2].time==='12:40-13:00' && groups.querySelector('.pause') && !groups.querySelector('.pause input') && draft.changes[0].done &&
            draft.changes[1].title==='Groceries' && !document.querySelector('#desk').hidden;
        """
        webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { result in
            guard (try? result.get() as? Bool) == true else { print(result); exit(1) }
            let passed = "PASS: offline WebKit, literal text, toggle, capture and proposal"
            guard CommandLine.arguments.count == 2, CommandLine.arguments[1] != "--narrow" else { print(passed); exit(0) }
            let output = URL(fileURLWithPath: CommandLine.arguments[1])
            webView.takeSnapshot(with: nil) { image, error in
                guard let tiff = image?.tiffRepresentation,
                      let bitmap = NSBitmapImageRep(data: tiff),
                      let png = bitmap.representation(using: .png, properties: [:])
                else { print(error?.localizedDescription ?? "No WebKit image"); exit(1) }
                let background = bitmap.colorAt(x: 0, y: 0)
                guard (0..<bitmap.pixelsHigh).contains(where: {
                    bitmap.colorAt(x: bitmap.pixelsWide / 2, y: $0) != background
                }) else { print("Blank WebKit capture"); exit(1) }
                do { try png.write(to: output, options: .atomic) }
                catch { print(error); exit(1) }
                print(passed)
                exit(0)
            }
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let test = BrowserTest()
test.run()
DispatchQueue.main.asyncAfter(deadline:.now()+20) { exit(1) }
app.run()
