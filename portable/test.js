const assert = require('node:assert/strict');
const model = require('./web/model.js');
const {spawnSync} = require('node:child_process');
const today = model.today();
const row = {id:'1',title:'Test <title>',done:false,day:today,time:'9 AM'};
const base = {version:1,date:today,savedDate:today,selectionID:'test',baseRevision:1,
  baseDigest:'hash',groups:[[],[row,{...row,id:'2'}],[]]};
const view = model.load(base);
assert.throws(()=>model.proposal(view));
assert.throws(()=>model.load({...base,groups:[[row],[row],[]]}));
assert.throws(()=>model.load({...base,date:'2000-01-01'}));
view.rows[1][1].done=true;
view.rows[1].push({title:'New',time:'',done:false});
const draft = JSON.parse(JSON.stringify(model.proposal(view)));
assert.deepEqual(draft.changes.map(t=>t.op),['set','add']);
assert.equal(draft.changes[0].id,'2');
assert.equal(draft.changes[1].id,undefined);
assert.equal(base.groups[1][1].done,false);
function call(args) {
  const input = [{id:1,method:'initialize',params:{protocolVersion:'2025-11-25'}},
    {method:'notifications/initialized'},{id:2,method:'tools/list'},
    {id:3,method:'tools/call',params:{name:'checklist_propose',arguments:{}}},
    {id:4,method:'tools/call',params:{name:'apply',arguments:{}}}];
  const result = spawnSync('python3',['-IB','mcp/checklist.py',...args],
    {input:input.map(msg=>JSON.stringify({jsonrpc:'2.0',...msg})).join('\n')+'\n',encoding:'utf8'});
  assert.equal(result.status,0);
  const lines = result.stdout.trim().split('\n').map(line=>JSON.parse(line));
  assert.equal(lines.length,4);
  assert.equal(lines[0].result.protocolVersion,'2025-11-25');
  assert.equal(lines[2].error.code,-32602);
  assert.equal(lines[3].error.code,-32602);
  return lines[1].result.tools.map(tool=>tool.name);
}
assert.deepEqual(call([]),['checklist_read','checklist_status']);
assert.equal(call(['--allow-proposals']).length,5);
console.log('PASS: web drafts, stale bases, duplicate titles, MCP handshake, tool isolation and no approval tool');
