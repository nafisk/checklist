import AppKit
import WebKit

@MainActor
final class BrowserTest: NSObject, WKNavigationDelegate {
    let web = WKWebView()
    func run() {
        web.navigationDelegate = self
        let folder = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("web")
        web.loadFileURL(folder.appendingPathComponent("index.html"), allowingReadAccessTo: folder)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let script = """
        const date = Checklist.today();
        const item = {id:'x',title:'<b>Example</b>',done:false,day:date,time:''};
        list = Checklist.load({version:1,baseRevision:1,baseDigest:'abc',selectionID:'demo',
            savedDate:date,date,groups:[[],[item],[]]});
        render();
        if (document.querySelector('#groups b')) throw Error('Injected markup');
        document.querySelector('#groups input').click();
        document.querySelector('#title').value='Groceries';
        document.querySelector('form').requestSubmit();
        let draft = Checklist.proposal(list);
        return draft.changes.length===2 && draft.changes[0].done &&
            draft.changes[1].title==='Groceries' && !document.querySelector('#desk').hidden;
        """
        webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .page) { result in
            guard (try? result.get() as? Bool) == true else { print(result); exit(1) }
            print("PASS: offline WebKit, literal text, toggle, capture and proposal")
            exit(0)
        }
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let test = BrowserTest()
test.run()
DispatchQueue.main.asyncAfter(deadline:.now()+20) { exit(1) }
app.run()
