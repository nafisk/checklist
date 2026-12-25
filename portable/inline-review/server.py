"""Local stdio MCP App prototype. Only the fixed example list is accessible."""
import json
from pathlib import Path
import subprocess
import sys
import os
import sqlite3

# The isolated interpreter omits the script directory from sys.path.
sys.path.append(str(Path(__file__).resolve().parent))
from review_state import QUESTIONS, review


ROOT = Path(__file__).resolve().parent
URI = 'ui://checklist-example/review.html'
MIME = 'text/html;profile=mcp-app'
CHOICE = dict(type='object', properties={
    'index': dict(type='integer', minimum=0, maximum=1),
    'slot': dict(type='string', maxLength=11)
}, required=['index','slot'], additionalProperties=False)

def tool(name, title, write=False):
    fields = {'revision': {'type':'integer','minimum':0}} if write else {}
    if name == 'add_sample':
        fields['choices'] = dict(type='array',items=CHOICE,minItems=1,maxItems=2)
    if name == 'submit_sample_decisions':
        fields['answers'] = dict(type='object', minProperties=1, additionalProperties=False,
                                 properties={key:dict(type='string',enum=['yes','skip']) for key in QUESTIONS})
    if name == 'mark_sample_debrief':
        fields['read'] = dict(type='boolean')
    ui = {'visibility':['app']} if write else {'resourceUri':URI, 'visibility':['model','app']}
    return dict(name=name, title=title, description=title+'. Uses fictional data in a separate store.',
                inputSchema=dict(type='object', properties=fields, required=list(fields), additionalProperties=False),
                annotations=dict(readOnlyHint=not write, destructiveHint=name.startswith('undo_'), openWorldHint=False),
                _meta={'ui':ui})

TOOLS = [tool('review_sample','Review sample checklist'),
         tool('add_sample','Add selected suggestions to sample checklist',True),
         tool('undo_sample','Undo last sample addition',True),
         tool('submit_sample_decisions','Record sample decisions only',True),
         tool('undo_sample_decisions','Undo last sample decision batch',True),
         tool('mark_sample_debrief','Change sample debrief visibility',True)]
RESOURCE = dict(uri=URI,name='Sample checklist',mimeType=MIME)
def invoke(name,args):
    target = next(t for t in TOOLS if t['name']==name)
    if not isinstance(args,dict) or set(args)!=set(target['inputSchema']['required']):
        raise ValueError
    if name in ('submit_sample_decisions','undo_sample_decisions','mark_sample_debrief'):
        try:
            saved = review(name,args)
            if review() != saved:
                raise RuntimeError
            return dict(content=[dict(type='text',text='Sample review updated. No external actions.')],
                        structuredContent=dict(review=saved))
        except (RuntimeError,sqlite3.Error):
            return dict(isError=True,content=[dict(type='text',text='Reload to verify the sample review.')])
    action = {'review_sample':'read','add_sample':'add','undo_sample':'undo'}[name]
    choices = args.get('choices',[])
    if type(args.get('revision',0)) is not int or type(choices) is not list or len(choices)>2:
        raise ValueError
    if action=='add' and not choices:
        raise ValueError
    for choice in choices:
        if (not isinstance(choice,dict) or set(choice)!={'index','slot'} or type(choice['index']) is not int
            or choice['index'] not in (0,1) or type(choice['slot']) is not str or len(choice['slot'])>11):
            raise ValueError
    run = subprocess.run([ROOT/'sample',action], input=json.dumps(dict(args,choices=choices)),
                         text=True,capture_output=True,timeout=6)
    if run.returncode:
        return dict(isError=True,content=[dict(type='text',text='Reload the sample to verify the latest list before retrying.')])
    result = json.loads(run.stdout)
    if action == 'read':
        result['review'] = review()
    return dict(content=[dict(type='text',text='Sample list verified. Revision '+str(result['revision']))],
                structuredContent=result)

def handle(req):
    method=req['method']
    params=req.get('params') or {}
    if method=='initialize':
        return dict(protocolVersion=params.get('protocolVersion','2025-11-25'),capabilities={'tools':{},'resources':{}},
                    serverInfo=dict(name='checklist-sample',version='0.1.0'))
    if method=='ping': return {}
    if method=='tools/list': return dict(tools=TOOLS)
    if method=='resources/list': return dict(resources=[RESOURCE])
    if method=='resources/templates/list': return dict(resourceTemplates=[])
    if method=='resources/read' and params.get('uri')==URI:
        html=(ROOT/'review.html').read_text().replace('data-host="preview"','data-host="mcp"')
        return dict(contents=[dict(RESOURCE,text=html)])
    if method=='tools/call': return invoke(params['name'],params.get('arguments',{}))
    raise KeyError

if __name__=='__main__':
    os.umask(0o077)
    for line in sys.stdin:
        try:
            request=json.loads(line)
            if not isinstance(request,dict) or 'id' not in request: continue
            reply=dict(jsonrpc='2.0',id=request['id'])
            try: reply['result']=handle(request)
            except KeyError: reply['error']=dict(code=-32601,message='Unsupported method')
            except (ValueError,TypeError,StopIteration): reply['error']=dict(code=-32602,message='Invalid selection')
            except (OSError,sqlite3.Error,subprocess.TimeoutExpired): reply['error']=dict(code=-32603,message='Refresh to check the sample list')
            print(json.dumps(reply),flush=True)
        except json.JSONDecodeError:
            continue
