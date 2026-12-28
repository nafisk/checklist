const assert = require('node:assert/strict');
const model = require('./web/model.js');
const vectors = require('../design/contracts.json');
const clock = {};
require('node:vm').runInNewContext(require('node:fs').readFileSync('web/clock.js','utf8'),clock);
for (const [input,expected] of vectors.clocks) assert.equal(clock.clockLabel(input),expected);
for (const [input,expected] of vectors.links) assert.equal(clock.calendarURL(input)||'',expected);
assert.equal(clock.eventLabel('14:00',{day:'2026-12-19',time:'2 PM',start:0},true,'2026-12-19'),'02:00 PM');
assert.equal(clock.eventLabel('14:00',{day:'2026-12-20',time:'2 PM'},false,'2026-12-19'),'02:00 PM · Check event');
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
assert.deepEqual(draft.changes.map(t=>t.op),['complete','add']);
assert.deepEqual(draft.changes[0],{op:'complete',id:'2',done:true});
assert(!model.validTitle('two\nlines')&&!model.validTitle('hidden\u202e'));
const late = model.load(base);
late.rows[1][0].event={url:'private'};
late.base={...late.base,date:'2000-01-01'};
assert.throws(()=>model.proposal(late));
assert(!JSON.stringify(model.snapshot(late)).includes('private'));
assert.equal(draft.changes[1].id,undefined);
assert.equal(base.groups[1][1].done,false);
function call(args) {
  const input = [{id:1,method:'initialize',params:{protocolVersion:'2025-11-25'}},
    {method:'notifications/initialized'},{id:2,method:'tools/list'},
    {id:3,method:'tools/call',params:{name:'checklist_propose',arguments:{}}},
    {id:4,method:'tools/call',params:{name:'apply',arguments:{}}}];
  if (!args.length) input.push({id:5,method:'tools/call',params:{name:'checklist_base',arguments:{}}});
  const result = spawnSync('python3',['-IB','mcp/checklist.py',...args],
    {env:{...process.env,CHECKLIST_CLI:'/dev/null/fixture'},input:input.map(msg=>JSON.stringify({jsonrpc:'2.0',...msg})).join('\n')+'\n',encoding:'utf8'});
  assert.equal(result.status,0);
  const lines = result.stdout.trim().split('\n').map(line=>JSON.parse(line));
  assert.equal(lines.length,input.length-1);
  assert.equal(lines[0].result.protocolVersion,'2025-11-25');
  for (const line of lines.slice(2)) assert.equal(line.error?.code,-32602);
  return lines[1].result.tools.map(tool=>tool.name);
}
assert.deepEqual(call([]),['checklist_read','checklist_status']);
assert.deepEqual(call(['--allow-proposals']).sort(),
  ['checklist_base','checklist_propose','checklist_read','checklist_status','checklist_validate']);
console.log('PASS: web drafts, stale bases, duplicate titles, MCP handshake, tool isolation and no approval tool');
