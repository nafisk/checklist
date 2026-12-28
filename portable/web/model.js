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
      if (row.kind !== undefined && (row.kind !== 'break' || row.done)) throw Error('Invalid entry type.');
      ids.add(row.id);
    }
    return {base, rows:structuredClone(base.groups)};
  },
  validTitle(title) {
    return !!title.trim() && [...title].length <= 500 && !/[\p{Cc}\p{Bidi_Control}\u2028\u2029]/u.test(title);
  },
  snapshot({base,rows}) {
    return {date:base.date,tasks:rows[1].map(({title,time,done,day,kind})=>({title,time,done,day,...(kind?{kind}:{})}))};
  },
  changed(row,original) {
    return !row.id || row.done!==original.done || row.time!==original.time;
  },
  changeCount({base, rows}) {
    return rows[1].filter((row,i)=>this.changed(row,base.groups[1][i])).length;
  },
  proposal({base, rows}) {
    if (base.date !== this.today()) throw Error('This list has expired. Export a fresh base.');
    const {version,selectionID,baseRevision,baseDigest,date} = base;
    const changes = [];
    rows[1].forEach(({id,title,done,time,kind},i)=>{
      if (kind==='break' && done) throw Error('Breaks cannot be completed.');
      const original = base.groups[1][i];
      if (!this.changed(rows[1][i], original)) return;
      if (id && time!==original.time) {
        if (kind || original.time || !/^([01]\d|2[0-3]):[0-5]\d$/.test(time)) throw Error('Choose a valid start time.');
        changes.push({op:'set',id,title,done,time,day:date});
        return;
      }
      if (id) changes.push({op:'complete',id,done});
      else {
        if (!this.validTitle(title)) throw Error('Enter a single-line title up to 500 characters.');
        changes.push({op:'add',title,done,time,day:date,...(kind?{kind}:{})});
      }
    });
    if (!changes.length || changes.length > 250) throw Error('Make 1–250 changes to Today before saving.');
    return {version,selectionID,baseRevision,baseDigest,date,agent:'Checklist Web',changes};
  }
};
if (typeof module !== 'undefined') module.exports = Checklist;
