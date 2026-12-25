from pathlib import Path
import subprocess,json,tempfile,shutil
from concurrent.futures import ThreadPoolExecutor
import sys
root=Path(__file__).resolve().parent
with tempfile.TemporaryDirectory() as tmp:
    for name in ['sample','review.html','server.py','review_state.py']:
        shutil.copy2(root/name,tmp)
    subprocess.run([tmp+'/sample','seed'],check=True,capture_output=True)
    def rpc(method,**params):
        request=json.dumps(dict(jsonrpc='2.0',method=method,id=1,params=params))
        response = subprocess.run([sys.executable,'-IB',tmp+'/server.py'],input=request+'\n',capture_output=True,
                                  text=True,check=True,timeout=10)
        return json.loads(response.stdout)
    def call(name,**args):
        return rpc('tools/call',name=name,arguments=args)['result']
    def read(): return call('review_sample')['structuredContent']
    tools=rpc('tools/list')['result']['tools']
    assert len(tools)==6 and all(t['_meta']['ui']['visibility']==['app'] and not t['annotations']['readOnlyHint'] for t in tools[1:])
    resource=rpc('resources/read',uri=tools[0]['_meta']['ui']['resourceUri'])['result']['contents'][0]
    assert 'data-host="mcp"' in resource['text']
    assert read()['revision']==0
    opts=[dict(index=0,slot='09:45-10:00'),dict(index=1,slot='')]
    for bad in [[opts[0],opts[0]],[dict(index=1,slot="09:45-10:00")]]:
        assert call('add_sample',choices=bad,revision=0)['isError']
    assert 'error' in rpc('tools/call',name='add_sample',arguments={'revision':0,'choices':opts,'file':'elsewhere'})
    def add(_): return call('add_sample',revision=0,choices=opts)
    with ThreadPoolExecutor(2) as pool: responses=list(pool.map(add,range(2)))
    assert sum('structuredContent' in r for r in responses)==1, responses
    result=read()
    assert len(result['tasks'])==2 and result['tasks'][1]['time']=='' and not result['suggestions']
    assert result['canUndo'] and result['revision']==1
    assert add(0)['isError']
    assert call('undo_sample',revision=0)['isError']
    assert call('undo_sample',revision=1)['structuredContent']['tasks']==[]
    assert read()['revision']==2 and len(read()['suggestions'])==2
    assert call('undo_sample',revision=2)['isError']
    print("PASS: app-only writes, invalid choices, concurrent adds, disk readback across restarts, stale approval, undo and replay")
    def vote(answers, revision=0):
        return call('submit_sample_decisions', revision=revision, answers=answers)
    def invalid(answers):
        return 'error' in rpc('tools/call', name='submit_sample_decisions',
                              arguments={'revision':0, 'answers':answers})
    assert invalid({}) and invalid({'accept_debrief':'other'}) and invalid({'new':'yes'})
    assert read()['review']['revision']==0
    change=call('mark_sample_debrief',revision=0,read=True)['structuredContent']['review']
    assert change['read'] and not change['answers'] and read()['review']==change
    assert vote({'accept_debrief':'yes'})['isError']
    first=vote({'accept_debrief':'yes'},1)['structuredContent']['review']
    assert first['answers']=={'accept_debrief':'yes'} and first['read']
    assert vote({'accept_debrief':'skip'},2)['isError']
    second=vote({'move_setup_chat':'skip'},2)['structuredContent']['review']
    assert second['answers']==dict(accept_debrief='yes',move_setup_chat='skip')
    assert call('undo_sample_decisions',revision=2)['isError']
    undone=call('undo_sample_decisions',revision=3)['structuredContent']['review']
    assert undone['answers']==first['answers'] and undone['read']
    restored=call('mark_sample_debrief',revision=4,read=False)['structuredContent']['review']
    assert not restored['read'] and restored['answers']==first['answers']
    assert read()['tasks']==[] and read()['revision']==2
    print('PASS: invalid answers, partial submission, stale batch, skip, undo, debrief restore, independent task state')
    batch=dict(accept_debrief='skip',move_setup_chat='yes')
    with tempfile.TemporaryDirectory() as fresh:
        for name in ['sample','review.html','server.py','review_state.py']:
            shutil.copy2(root/name,fresh)
        tmp=fresh
        subprocess.run([tmp+'/sample','seed'],check=True,capture_output=True)
        with ThreadPoolExecutor(2) as pool:
            attempts=list(pool.map(vote,[batch,batch]))
        assert sum('structuredContent' in r for r in attempts)==1
        assert read()['review']['answers']==batch
        assert call('undo_sample_decisions',revision=1)['structuredContent']['review']['answers']=={}
    print('PASS: atomic two-answer submission, concurrent replay, batch undo')
