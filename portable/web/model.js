'use strict';
const Checklist = {
  today() {
    return new Intl.DateTimeFormat('sv-SE', {timeZone:'America/New_York'}).format(new Date());
  },
  load(base) {
    if (base.version !== 1 || !Number.isSafeInteger(base.baseRevision) || base.baseRevision < 0 ||
        typeof base.selectionID !== 'string' || typeof base.baseDigest !== 'string' ||
        !Array.isArray(base.groups) || base.groups.length !== 3 || !base.groups.every(Array.isArray))
      throw Error('Choose a Checklist proposal base.');
    if (base.date !== this.today() || base.savedDate !== base.date)
      throw Error('Start today on the Mac and export a fresh base.');
    const ids = new Set();
    for (const row of base.groups.flat()) {
      if (!row || !row.id || !row.title || typeof row.done !== 'boolean' ||
          ![row.id,row.title,row.day,row.time].every(x=>typeof x === 'string') || ids.has(row.id))
        throw Error('Invalid task or duplicate ID.');
      ids.add(row.id);
    }
    return {base, rows:structuredClone(base.groups)};
  },
  proposal({base, rows}) {
    if (base.date !== this.today()) throw Error('This list has expired. Export a fresh base.');
    const {version,selectionID,baseRevision,baseDigest,date} = base;
    const changes = [];
    rows[1].forEach(({id,title,done,time},i)=>{
      if (id && done === base.groups[1][i].done) return;
      changes.push({op:id?'set':'add',id,title,done,time,day:date});
    });
    if (!changes.length || changes.length > 250) throw Error('Make 1–250 changes to Today before saving.');
    return {version,selectionID,baseRevision,baseDigest,date,agent:'Checklist Web',changes};
  }
};
if (typeof module !== 'undefined') module.exports = Checklist;
