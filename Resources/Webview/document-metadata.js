// Keep presentation out of the source range map. Only a recognized, terminal
// v1 record belongs to us. Other comments, future versions and malformed JSON
// stay in the author's source. Anchors never store copies of deleted text.
window.DocumentMetadata = (() => {
  const marker = /(?:\r?\n){2}<!-- edit-md:v1 (\{[^\r\n]*\}) -->(?:\r?\n)?$/;
  function split(source) {
    const match=marker.exec(source);
    if(match) try {
      const data=JSON.parse(match[1]);
      if(Array.isArray(data.styles) && Array.isArray(data.tables) &&
         Object.keys(data).every(k=>['styles','tables','remember'].includes(k)))
        return {source:source.slice(0,match.index),data};
    } catch { /* Leave unrecognized source untouched. */ }
    return {source,data:null};
  }
  function hash(text) {
    let a=2166136261,b=5381;
    for(let i=0;i<text.length;i++){
      const n=text.charCodeAt(i);
      a=Math.imul(a^n,16777619); b=Math.imul(b,33)^n;
    }
    return (a>>>0).toString(36)+'.'+(b>>>0).toString(36);
  }
  function blocks(doc) {
    const items=[],index=new Map();
    doc.descendants((node,pos)=>{
      if(!node.isTextblock && node.type.name!=='table')return;
      const text=node.textBetween(0,node.content.size,'\n','\ufffc');
      const key=node.type.name+'.'+hash(text);
      const item={node,pos,key,text,i:items.length};
      items.push(item);
      if(!index.has(key))index.set(key,[]);
      index.get(key).push(item);
    });
    return {items,index,order:hash(items.map(x=>x.key).join('|'))};
  }
  const styles=new Set(['underline','highlight','textStyle']);
  const anchor=(block,map)=>map.index.get(block.key).length===1
    ? {key:block.key} : {key:block.key,i:block.i,order:map.order};
  function locate(record,map) {
    if(!record)return;
    const matches=map.index.get(record.key);
    if(record.order!==undefined)return record.order===map.order && map.items[record.i]?.key===record.key ? map.items[record.i] : undefined;
    return matches?.length===1 ? matches[0] : undefined;
  }
  function widths(node) {
    const values=[];
    node.firstChild?.forEach(cell=>values.push(cell.attrs.colwidth?.[0]||0));
    return values;
  }
  function tableState(doc,all=false) {
    const map=blocks(doc),tables=[];
    for(const block of map.items)if(block.node.type.name==='table'){
      const sizes=widths(block.node);
      if(all || sizes.some(Boolean))tables.push({...anchor(block,map),sizes});
    }
    return tables;
  }
  function restore(tr,data) {
    if(!data)return tr;
    const map=blocks(tr.doc),schema=tr.doc.type.schema;
    for(const record of data.styles||[]){
      const block=locate(record,map);
      if(!block?.node.isTextblock)continue;
      const {start,end,marks}=record;
      if(!Number.isInteger(start)||!Number.isInteger(end)||start<0||end<=start||end>block.node.content.size||!Array.isArray(marks))continue;
      const from=block.pos+1+start,to=block.pos+1+end;
      for(const entry of marks){
        const valid=styles.has(entry?.type) && (entry.type==='underline' ||
          (entry.type==='highlight' && entry.color===null) ||
          (typeof entry.color==='string' && /^#(?:[\da-f]{6}|[\da-f]{8})$/i.test(entry.color)));
        // A bad palette entry may fall back to emphasis only at a verified
        // location. Ambiguous or missing content never gets a guessed style.
        const type=schema.marks[valid?entry.type:'bold'];
        if(type && block.node.type.allowsMarkType(type))tr.addMark(from,to,type.create(valid?{color:entry.color}:null));
      }
    }
    for(const record of data.tables||[]){
      const block=locate(record,map);
      if(block?.node.type.name!=='table')continue;
      const sizes=record.sizes;
      if(!Array.isArray(sizes)||sizes.length!==block.node.firstChild.childCount||
         !sizes.every(n=>Number.isInteger(n)&&n>=0&&n<=100000))continue;
      block.node.forEach((row,offset)=>row.forEach((cell,inner,i)=>{
        if(cell.attrs.colspan!==1||cell.attrs.rowspan!==1||i>=sizes.length)return;
        tr.setNodeMarkup(block.pos+2+offset+inner,null,{...cell.attrs,colwidth:sizes[i]?[sizes[i]]:null});
      }));
    }
    return tr;
  }
  function apply(editor,data) {
    if(!data)return;
    const tr=restore(editor.state.tr,data);
    if(tr.docChanged)editor.view.dispatch(tr.setMeta('preventUpdate',true).setMeta('addToHistory',false));
  }
  function project(doc,Transform,mode,legacy) {
    // Avoid hashing the entire document on each keystroke for ordinary
    // Markdown. Build the lookup only when a palette mark actually exists.
    let map;
    doc.descendants(node=>{
      if(!map && node.isText && node.marks.some(m=>styles.has(m.type.name)&&!legacy?.has(m)))map=blocks(doc);
      return !map;
    });
    if(!map)return {doc,styles:[]};
    const tr=new Transform(doc),records=[];
    for(const block of map.items){
      if(!block.node.isTextblock)continue;
      block.node.forEach((node,start)=>{
        if(!node.isText)return;
        const marks=[];
        for(const mark of node.marks){
          if(!styles.has(mark.type.name)||legacy?.has(mark))continue;
          const color=mark.attrs.color??null;
          if(color!==null && !/^#(?:[\da-f]{6}|[\da-f]{8})$/i.test(color))continue;
          const from=block.pos+1+start,to=from+node.nodeSize;
          tr.removeMark(from,to,mark);
          if(mode==='bold')tr.addMark(from,to,doc.type.schema.marks.bold.create());
          marks.push({type:mark.type.name,color});
        }
        if(marks.length)records.push({...anchor(block,map),start,end:start+node.nodeSize,marks});
      });
    }
    return {doc:tr.doc,styles:records};
  }
  function write(source,doc,Transform,mode='save',remember=false) {
    const projected=project(doc,Transform,mode,source.legacy);
    const body=source.serialize(projected.doc);
    if(mode!=='save')return body;
    const data={styles:projected.styles,tables:remember?tableState(doc):[],remember};
    if(!remember&&!data.styles.length)return body;
    const eol=body.includes('\r\n')?'\r\n':'\n';
    return body+eol+eol+'<!-- edit-md:v1 '+JSON.stringify(data)+' -->'+eol;
  }
  function legacyMarks(doc) {
    const marks=new WeakSet();
    doc.descendants(node=>node.marks.forEach(mark=>{if(styles.has(mark.type.name))marks.add(mark)}));
    return marks;
  }
  return {split,apply,restore,write,tableState,legacyMarks};
})();
