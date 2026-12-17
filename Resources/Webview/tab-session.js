// ProseMirror history is a pair of branches of inverse steps, maps and
// selection bookmarks. Serialize only known types, and verify decoding before
// allowing the native host to release a web view.
window.TabSession = function(tools) {
  const {historyKey,HistoryState,Branch,Item,RopeSequence,Step,StepMap,Selection,bookmarks,all}=tools;
  function bookmark(value) {
    if(!value)return null;
    if(value===all)return ['all'];
    const kind=Object.keys(bookmarks).find(k=>value instanceof bookmarks[k]);
    if(!kind)throw Error('Unsupported history bookmark');
    return [kind,value.anchor??value.pos,value.head];
  }
  function encode(branch) {
    const items=[];
    branch.items.forEach(item=>{
      items.push([item.map.ranges,item.map.inverted,item.step?.toJSON(),bookmark(item.selection),item.mirrorOffset]);
    });
    return {count:branch.eventCount,items};
  }
  function decode(branch,schema) {
    const items=branch.items.map(([ranges,inverted,step,b,offset])=>{
      const selection=!b?undefined:b[0]==='all'?all:new bookmarks[b[0]](b[1],b[2]);
      return new Item(new StepMap(ranges,inverted),step?Step.fromJSON(schema,step):undefined,selection,offset??undefined);
    });
    return new Branch(RopeSequence.from(items),branch.count);
  }
  function pack(ed) {
    if(!ed)return null;
    const history=historyKey.getState(ed.state);
    return {selection:ed.state.selection.toJSON(),done:history&&encode(history.done),
      undone:history&&encode(history.undone),marks:ed.state.storedMarks?.map(mark=>mark.toJSON())};
  }
  function unpack(ed,record) {
    const tr=ed.state.tr;
    tr.setSelection(Selection.fromJSON(tr.doc,record.selection));
    if(record.marks)tr.setStoredMarks(record.marks.map(m=>ed.schema.markFromJSON(m)));
    if(record.done)tr.setMeta(historyKey,{historyState:new HistoryState(
      decode(record.done,ed.schema),decode(record.undone,ed.schema),null,0,-1)});
    return tr.setMeta('preventUpdate',true).setMeta('addToHistory',false);
  }
  return {
    capture(ed) {
      if(ed.view.composing)throw Error('Composition in progress');
      const record=pack(ed);
      unpack(ed,JSON.parse(JSON.stringify(record)));
      return record;
    },
    restore(ed,record) { if(record)ed.view.dispatch(unpack(ed,record)); }
  };
};
