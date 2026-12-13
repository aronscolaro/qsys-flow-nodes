"use strict";

const el = id => document.getElementById(id);
const rpc = (op,data) => window.webkit.messageHandlers.studio.postMessage(data === undefined ? {op} : {op,data});
const clone = value => JSON.parse(JSON.stringify(value));
const arr = value => Array.isArray(value) ? value : [];
const groupColors = {"Q-SYS":"#217a70","Values":"#3b739e","Logic and math":"#6965a0","Variables and tables":"#855d94","Functions":"#a36737","Program flow":"#54804d"};
const quick = ["On button press","Show message","After delay","UCI control","When control changes","Set control"];
let meta, graph, doc, selected=null, selectedWire=null, activePin=null, drag=null;
let scale=1, dirty=false, history=[], forward=[], drawFrame=0, ready=false;
let generation=0, simulation=null, running=false, building=false, timer=0, draftSequence=0;
const positions=new Map(), widgetViews=new Map();
let edgeNodes=[], ghost=null;

function dom(tag,cls,txt) {
    const n=document.createElement(tag);
    if (cls) n.className=cls;
    if (txt!==undefined) n.textContent=txt;
    return n;
}
function button(label, action, cls) {
    const b=dom("button",cls,label); b.type="button";
    b.addEventListener("click",action);
    return b;
}
function info(message, error=false) {
    el("status").textContent=message;
    el("status").classList.toggle("error",error);
}
function errorMessage(e) { return (e?.message || String(e)).replace(/^(?:Error: )+/,"").replace(/^.*?studio\.lua:\d+: /,""); }
function findNode(id) { return doc.nodes.find(n => n.id===id); }
function nodeLabel(n) {
    const summary=graph.summary(n);
    return summary ? n.op+" · "+summary : n.op;
}
function pushHistory() {
    history.push(clone(doc));
    if (history.length>80) history.shift();
    forward=[];
    historyButtons();
}
function historyButtons() {
    el("undo").disabled=!history.length;
    el("redo").disabled=!forward.length;
}
function writeDraft() {
    const sequence=++draftSequence;
    el("draft-status").textContent="Saving draft…";
    rpc("draft",{document:doc,dirty}).then(() => {
        if (sequence===draftSequence) el("draft-status").textContent=dirty?"Draft saved on this Mac":"Saved on this Mac";
    }).catch(e => { if (sequence===draftSequence) info("Could not save the draft. "+errorMessage(e),true); });
}
function markEdited(logic=true) {
    dirty=true;
    if (logic && el("events").classList.contains("issues")) clearPreview();
    if (logic && (running || building)) {
        stopRun();
        info("Automation changed. Click Run to test your edits.");
    }
    writeDraft();
}
function install(source,isDirty=false) {
    stopRun();
    doc=graph.normalize(source);
    dirty=isDirty; selected=null; selectedWire=null; activePin=null;
    history=[]; forward=[]; scale=1;
    el("title").value=doc.name;
    renderGraph(); renderInspector(); historyButtons();
    el("viewport").scrollTo(0,0);
    if (doc.nodes.length) requestAnimationFrame(fit);
}
function restoreHistory(backwards) {
    const from=backwards?history:forward, to=backwards?forward:history;
    if (!from.length) return;
    to.push(clone(doc)); doc=from.pop();
    if (!findNode(selected)) selected=null;
    selectedWire=null; activePin=null;
    el("title").value=doc.name; historyButtons(); markEdited();
    renderGraph(); renderInspector(); info(backwards?"Edit undone.":"Edit restored.");
}
function renderPalette() {
    const palette=el("palette"), filter=el("search").value.trim().toLowerCase();
    palette.replaceChildren();
    function entry(name,parent) {
        const b=button(name,() => addNode(name),"palette-node");
        b.draggable=true; b.dataset.op=name; b.setAttribute("aria-label","Add "+name);
        const plus=dom("span","plus","+"); plus.setAttribute("aria-hidden","true"); b.append(plus);
        b.title=graph.ops.get(name).help;
        b.addEventListener("dragstart",e => {e.dataTransfer.setData("text/plain",name); e.dataTransfer.effectAllowed="copy";});
        parent.append(b);
    }
    if (!filter) {
        const box=dom("div","group quick");
        for (const name of quick.slice(0,2)) entry(name,box);
        palette.append(box);
    }
    const grouped=new Map();
    for (const op of meta.catalog) {
        if (filter && !(op.name+" "+op.category).toLowerCase().includes(filter)) continue;
        if (!grouped.has(op.category)) grouped.set(op.category,[]);
        grouped.get(op.category).push(op.name);
    }
    for (const [category,names] of grouped) {
        const box=dom("details","group");
        box.open=Boolean(filter)||category==="Q-SYS";
        box.append(dom("summary",null,category));
        for (const name of names) if (filter || !quick.slice(0,2).includes(name)) entry(name,box);
        palette.append(box);
    }
    if (!grouped.size) palette.append(dom("p","hint","No matching nodes."));
}
function place() {
    const v=el("viewport"), prev=findNode(selected);
    const x0=v.scrollLeft/scale+34, y0=v.scrollTop/scale+38;
    const x=prev?prev.x+248:x0, y=prev?prev.y:y0;
    for (let row=0;row<doc.nodes.length+2;row++) {
        for (const candidate of [x,x0,x0+248]) {
            const top=y+row*149;
            if (doc.nodes.every(n => Math.abs(n.x-candidate)>210||Math.abs(n.y-top)>121)) return [candidate,top];
        }
    }
    return [x,y];
}
function addNode(op,where) {
    if (!ready || !graph.ops.has(op)) return;
    const point=where || place(), pin=activePin;
    pushHistory();
    const n=graph.add(doc,op,Math.max(8,point[0]),Math.max(8,point[1]));
    let connected=false;
    if (pin) {
        const mate=graph.ports(n).find(p => graph.relation(doc,pin,p));
        if (mate) { graph.wire(doc,pin,mate); connected=true; }
    }
    activePin=null; selected=n.id; selectedWire=null;
    renderGraph(); renderInspector(); markEdited(); reveal(n.id);
    info(connected?"Node added and connected.":op+" added. Select a pin to make a connection.");
}
function reveal(id) {
    const card=positions.get(id)?.element;
    if (!card) return;
    const c=card.getBoundingClientRect(), v=el("viewport").getBoundingClientRect();
    if (c.left<v.left || c.right>v.right || c.top<v.top || c.bottom>v.bottom) card.scrollIntoView({block:"nearest",inline:"nearest"});
}
function selectNode(id) {
    selected=id; selectedWire=null;
    for (const [key,card] of positions) card.element.classList.toggle("selected",key===id);
    renderInspector(); queueDrawing();
}
function removeSelection() {
    if (selectedWire) {
        const {node,pin}=selectedWire;
        pushHistory(); delete findNode(node).inputs[pin];
    } else if (selected) {
        pushHistory(); graph.remove(doc,selected); selected=null;
    } else return;
    selectedWire=null; activePin=null;
    renderGraph(); renderInspector(); markEdited(); info("Selection removed.");
}
function applyWire(a,b) {
    const snapshot=clone(doc);
    try {
        graph.wire(doc,a,b);
        history.push(snapshot); if (history.length>80) history.shift();
        forward=[]; historyButtons();
        activePin=null; selectedWire=null; markEdited(); renderGraph(); renderInspector();
        info("Connected. Click Run to test the automation.");
    } catch(e) { info(errorMessage(e),true); highlightPins(); }
}
function pickPin(p) {
    selectedWire=null;
    if (activePin?.node===p.node && activePin.pin===p.pin) {activePin=null;highlightPins();queueDrawing();return;}
    if (activePin) {applyWire(activePin,p);return;}
    activePin=p;
    selectNode(p.node);
    highlightPins();
    info("Choose a highlighted pin, or add a compatible node from the library. Esc cancels.");
}
function highlightPins() {
    for (const item of positions.values()) for (const {element,p} of item.ports.values()) {
        element.classList.toggle("active",!!activePin && activePin.node===p.node && activePin.pin===p.pin);
        element.classList.toggle("compatible",!!activePin && !!graph.relation(doc,activePin,p));
    }
}
function portElement(p) {
    const b=dom("button","port "+p.side+(p.exec?" exec":""));
    b.type="button"; b.dataset.id=p.node; b.dataset.pin=p.pin;
    b.setAttribute("aria-label",p.label+" "+(p.side==="out"?"output":"input")+" on "+nodeLabel(findNode(p.node)));
    b.title=(p.exec?"Execution":"Value")+(p.optional?" · optional":"")+" · click or drag to connect";
    b.append(dom("span","dot"),dom("span",null,p.label));
    b.addEventListener("pointerdown",e => {
        if (e.button!==0) return;
        e.preventDefault(); e.stopPropagation();
        drag={type:"wire",pin:p,startX:e.clientX,startY:e.clientY,point:null,moved:false};
        b.setPointerCapture(e.pointerId);
    });
    b.addEventListener("click",e => { if (e.detail===0) pickPin(p); });
    return b;
}
function cardFor(n) {
    const d=graph.ops.get(n.op), card=dom("article","card");
    card.style.setProperty("--accent",groupColors[d.category] || "#537e63");
    card.dataset.node=n.id; card.dataset.op=n.op;
    card.style.left=n.x+"px";card.style.top=n.y+"px";card.classList.toggle("selected",n.id===selected);
    const head=dom("header"); head.tabIndex=0; head.setAttribute("role","button"); head.setAttribute("aria-label","Edit "+nodeLabel(n));
    head.append(dom("strong",null,n.op),dom("span","summary",graph.summary(n)));
    head.addEventListener("pointerdown",e => {
        if (e.button!==0) return;
        e.preventDefault(); activePin=null; selectNode(n.id); highlightPins();
        drag={type:"move",id:n.id,startX:e.clientX,startY:e.clientY,x:n.x,y:n.y,moved:false};
        head.setPointerCapture(e.pointerId);
    });
    head.addEventListener("click",e => { if (e.detail===0) selectNode(n.id); });
    head.addEventListener("keydown",e => {if (e.key==="Enter" || e.key===" ") {e.preventDefault(); selectNode(n.id);}});
    card.append(head);
    const row=dom("div","card-ports"), left=dom("div","port-col"),right=dom("div","port-col"),ports=new Map();
    for (const p of graph.ports(n)) {
        const b=portElement(p);
        b.classList.toggle("wired",Boolean(p.slot && n.inputs[p.pin]));
        (p.side==="out"?right:left).append(b);
        ports.set(p.pin,{element:b,p});
    }
    row.append(left,right);card.append(row);
    positions.set(n.id,{element:card,ports});
    return card;
}
function sizeWorld() {
    const v=el("viewport");
    let w=Math.max(850,v.clientWidth/scale+1),h=Math.max(500,v.clientHeight/scale+1);
    for (const n of doc.nodes) {
        w=Math.max(w,n.x+290);
        h=Math.max(h,n.y+(positions.get(n.id)?.element.offsetHeight||110)+78);
    }
    el("sizer").style.width=w*scale+"px"; el("sizer").style.height=h*scale+"px";
    el("world").style.width=w+"px"; el("world").style.height=h+"px";
    el("world").style.transform="scale("+scale+")"; el("zoom").textContent=Math.round(scale*100)+"%";
}
function worldPoint(x,y) {
    const r=el("world").getBoundingClientRect();
    return {x:(x-r.left)/scale,y:(y-r.top)/scale};
}
function pinPoint(p) {
    const b=positions.get(p.node)?.ports.get(p.pin)?.element.querySelector(".dot");
    if (!b) return null;
    const r=b.getBoundingClientRect();
    return worldPoint(r.left+r.width/2,r.top+r.height/2);
}
function pathFor(a,b) {
    const delta=Math.min(140,Math.max(38,Math.abs(b.x-a.x)*0.45));
    return "M "+a.x+" "+a.y+" C "+(a.x+delta)+" "+a.y+", "+(b.x-delta)+" "+b.y+", "+b.x+" "+b.y;
}
function svgPath(cls) {
    const p=document.createElementNS("http://www.w3.org/2000/svg","path");p.setAttribute("class",cls);return p;
}
function wirePaths() {
    const svg=el("wires"); svg.replaceChildren();
    edgeNodes=graph.edges(doc).map(edge => {
        const line=svgPath("wire"+(edge.slot.exec?" exec":"")),hit=svgPath("wire-hit");
        hit.addEventListener("click",e => {
            e.stopPropagation(); activePin=null; selected=null; selectedWire=edge.slot;
            for (const {element} of positions.values()) element.classList.remove("selected");
            highlightPins(); renderInspector(); queueDrawing();
        });
        svg.append(line,hit);
        return {...edge,line,hit};
    });
    ghost=svgPath("wire pending");svg.append(ghost);queueDrawing();
}
function drawWires() {
    drawFrame=0;
    if (!doc) return;
    for (const edge of edgeNodes) {
        const a=pinPoint(edge.slot),b=pinPoint(edge.source);
        if (!a||!b) continue;
        const path=edge.slot.side==="out"?pathFor(a,b):pathFor(b,a);
        edge.line.setAttribute("d",path);edge.hit.setAttribute("d",path);
        edge.line.classList.toggle("chosen",selectedWire?.node===edge.slot.node && selectedWire.pin===edge.slot.pin);
    }
    if (ghost && drag?.type==="wire" && drag.moved && drag.point) {
        const a=pinPoint(drag.pin),b=drag.point;
        ghost.setAttribute("d",drag.pin.side==="out"?pathFor(a,b):pathFor(b,a));
    } else ghost?.removeAttribute("d");
}
function queueDrawing() { if (!drawFrame) drawFrame=requestAnimationFrame(drawWires); }
function renderGraph() {
    const container=el("nodes"); container.replaceChildren(); positions.clear();
    for (const n of doc.nodes) container.append(cardFor(n));
    el("empty").hidden=doc.nodes.length!==0;
    el("node-count").textContent=doc.nodes.length+" "+(doc.nodes.length===1?"node":"nodes");
    sizeWorld();wirePaths();highlightPins();
}
function fit() {
    if (!doc.nodes.length) {scale=1; sizeWorld(); el("viewport").scrollTo(0,0); return;}
    const xs=doc.nodes.map(n=>n.x),ys=doc.nodes.map(n=>n.y),v=el("viewport");
    const left=Math.min(...xs),top=Math.min(...ys),right=Math.max(...xs)+196;
    const bottom=Math.max(...doc.nodes.map(n=>n.y+positions.get(n.id).element.offsetHeight));
    scale=Math.max(0.22,Math.min(1.15,(v.clientWidth-48)/Math.max(196,right-left),(v.clientHeight-45)/Math.max(80,bottom-top)));
    sizeWorld();v.scrollTo(Math.max(0,left*scale-22),Math.max(0,top*scale-22));queueDrawing();
}
function zoomBy(delta) {
    const v=el("viewport"),x=(v.scrollLeft+v.clientWidth/2)/scale,y=(v.scrollTop+v.clientHeight/2)/scale;
    scale=Math.max(.22,Math.min(1.8,scale+delta));sizeWorld();
    v.scrollTo(x*scale-v.clientWidth/2,y*scale-v.clientHeight/2);queueDrawing();
}
window.addEventListener("pointermove",e => {
    if (!drag) return;
    const dx=e.clientX-drag.startX,dy=e.clientY-drag.startY;
    if (!drag.moved && Math.hypot(dx,dy)<4) return;
    if (!drag.moved && drag.type==="move") pushHistory();
    drag.moved=true;
    if (drag.type==="wire") {activePin=drag.pin;drag.point=worldPoint(e.clientX,e.clientY);highlightPins();}
    if (drag.type==="move") {
        const n=findNode(drag.id);
        n.x=Math.max(5,Math.round(drag.x+dx/scale));n.y=Math.max(5,Math.round(drag.y+dy/scale));
        const c=positions.get(n.id).element; c.style.left=n.x+"px";c.style.top=n.y+"px";sizeWorld();
    }
    queueDrawing();
});
window.addEventListener("pointerup",e => {
    if (!drag) return;
    const completed=drag;drag=null;
    if (completed.type==="wire") {
        const target=document.elementFromPoint(e.clientX,e.clientY)?.closest(".port");
        if (completed.moved && target) applyWire(completed.pin,graph.port(doc,target.dataset.id,target.dataset.pin));
        else if (!completed.moved) pickPin(completed.pin);
        else {activePin=completed.pin;highlightPins();info("Select a compatible pin to finish the connection.");}
    } else if (completed.moved) markEdited(false);
    queueDrawing();
});
window.addEventListener("pointercancel",() => {if (drag?.moved && drag.type==="move") markEdited(false);drag=null;activePin=null;highlightPins();queueDrawing();});

function fieldRow(label,control) {
    const row=dom("label","field");row.append(dom("span",null,label),control);return row;
}
function option(value,label) { const item=dom("option",null,label);item.value=value;return item; }
function updateSummary(n) {
    const card=positions.get(n.id)?.element;
    if (card) {
        card.querySelector(".summary").textContent=graph.summary(n);
        card.querySelector("header").setAttribute("aria-label","Edit "+nodeLabel(n));
        for (const {element,p} of positions.get(n.id).ports.values()) {
            element.setAttribute("aria-label",p.label+" "+(p.side==="out"?"output":"input")+" on "+nodeLabel(n));
        }
    }
}
function propertyControl(n,key) {
    const f=meta.properties[key];
    const isNumber=f.type==="integer"||f.type==="double";
    let input;
    if (f.type==="enum") {
        input=dom("select");
        for (const choice of f.choices) input.append(option(choice,choice));
    } else if (key==="Text" || key==="Message") {
        input=dom("textarea");input.rows=2;
    } else {
        input=dom("input");
        input.type=isNumber?"number":"text";
        if (isNumber) {input.step=f.type==="integer"?"1":"any";if (f.min!==undefined) input.min=f.min;if (f.max!==undefined) input.max=f.max;}
    }
    input.value=graph.value(n,key);
    input.dataset.field=key;
    let began=false;
    input.addEventListener("focus",()=>{began=false;});
    input.addEventListener(f.type==="enum"?"change":"input",()=>{
        let value=input.value;
        if (isNumber) {if (value.trim()==="" || !Number.isFinite(input.valueAsNumber)) return;value=input.valueAsNumber;}
        if (value===graph.value(n,key)) return;
        if (!began) {pushHistory();began=true;}
        n.fields[key]=value;updateSummary(n);markEdited();
        if (key==="Widget" || key==="API preset") renderInspector();
    });
    if (isNumber) input.addEventListener("blur",()=>{input.value=graph.value(n,key);});
    return fieldRow(key,input);
}
function pinSelect(n,p) {
    const select=dom("select");select.dataset.inlet=p.pin;
    select.append(option("",p.optional?"Unconnected (optional)":"Choose node…"));
    for (const from of doc.nodes) {
        if (from.id===n.id) continue;
        const other=graph.ports(from).find(point=>graph.relation(doc,p,point));
        if (other) select.append(option(from.id,nodeLabel(from)));
        else if (n.inputs[p.pin]===from.id) select.append(option(from.id,nodeLabel(from)+" (incompatible)"));
    }
    select.value=n.inputs[p.pin]||"";
    select.addEventListener("change",()=>{
        if (!select.value) {
            pushHistory();delete n.inputs[p.pin];markEdited();renderGraph();renderInspector();
        } else {
            const mate=graph.ports(findNode(select.value)).find(item=>graph.relation(doc,p,item));
            applyWire(p,mate);
            select.value=n.inputs[p.pin]||"";
        }
    });
    return fieldRow(p.label,select);
}
function renderInspector() {
    const box=el("inspect");box.replaceChildren();
    if (selectedWire) {
        const n=findNode(selectedWire.node);
        box.append(dom("h3","details-head","Connection"),dom("p","help",n.op+" · "+selectedWire.label),
            button("Disconnect",removeSelection,"remove"));
        return;
    }
    const n=findNode(selected);
    if (!n) {box.append(dom("p","hint","Select a node to edit its properties and connections."));return;}
    const d=graph.ops.get(n.op);
    const help=n.op==="UCI control"?"Creates a control on your UCI. Choose its widget and connect its Result to an event, reader or writer.":d.help;
    box.append(dom("h3","details-head",n.op),dom("p","help",help));
    const advanced=dom("details","advanced");advanced.append(dom("summary",null,"Advanced properties"));
    const advancedKeys=["Control ID","Display ID","Panel order","Pin direction","Minimum","Maximum"];
    for (const key of d.fields) {
        if (["Minimum","Maximum"].includes(key) && !["Fader","Integer knob"].includes(graph.value(n,"Widget"))) continue;
        if (key==="API name" && graph.value(n,"API preset")!=="Custom") continue;
        (advancedKeys.includes(key)?advanced:box).append(propertyControl(n,key));
    }
    const slots=graph.ports(n).filter(p=>p.slot);
    if (slots.length) {
        box.append(dom("h3","subhead","Connections"));
        for (const p of slots) box.append(pinSelect(n,p));
    }
    if (d.kind==="statement"||d.kind==="call") {
        const stage=dom("select");
        for (const [v,l] of [["Program","Runtime"],["Shared","Shared"],["Designer","Designer"]]) stage.append(option(v,l));
        stage.value=n.stage||"Program";
        const consumed=doc.nodes.some(node=>Object.values(node.inputs).includes(n.id));
        stage.disabled=consumed;
        stage.title=consumed?"Runs inside the node connected to it.":"Execution stage for this top-level node.";
        stage.onchange=()=>{pushHistory();n.stage=stage.value;markEdited();};
        advanced.append(fieldRow("Top-level stage",stage));
    }
    if (advanced.childElementCount>1) box.append(advanced);
    box.append(button("Remove node",removeSelection,"remove"));
}

function clearPreview() {
    widgetViews.clear();el("controls").replaceChildren(dom("p","hint","Run your automation to test its controls here."));
    el("events-title").textContent="Lua events";
    el("events").classList.remove("issues");
    for (const item of positions.values()) item.element.classList.remove("has-issue");
    el("events").replaceChildren(dom("p","hint","Control changes and Lua output appear here."));
    el("live-tag").textContent="";el("live-tag").classList.remove("live");
}
function showIssues(issues) {
    const box=el("events");
    el("events-title").textContent="Graph issues";
    box.replaceChildren();box.classList.add("issues");
    for (const issue of issues) {
        positions.get(issue.node)?.element.classList.add("has-issue");
        const focusIssue=()=>{
            selectNode(issue.node);
            reveal(issue.node);
            el("inspect").querySelector('[data-inlet="'+issue.pin+'"]')?.focus({preventScroll:true});
        };
        box.append(button(issue.message,focusIssue,"issue"));
    }
    info(issues.length+(issues.length===1?" connection needs attention.":" connections need attention.")+" Select an issue to edit its node.",true);
}
function stopRun() {
    generation++;clearTimeout(timer);
    running=false;building=false;simulation=null;
    el("run").textContent="▶ Run";el("run").disabled=false;el("stop").hidden=true;
    if (ready) rpc("stop").catch(()=>{});
    clearPreview();
}
function watchTimers(epoch) {
    clearTimeout(timer);
    if (!running||!simulation?.hasTimers) return;
    timer=setTimeout(async()=>{
        if (epoch!==generation) return;
        try {
            const next=await rpc("tick");
            if (epoch!==generation) return;
            if (next) updateSimulation(next);
            watchTimers(epoch);
        } catch(e) {if (epoch===generation) {stopRun();info(errorMessage(e),true);}}
    },35);
}
async function inputControl(id,value) {
    if (!running) return;
    const epoch=generation;
    try {
        const next=await rpc("input",{id,value});
        if (epoch!==generation) return;
        updateSimulation(next);watchTimers(epoch);
    } catch(e) {if (epoch===generation) {stopRun();info(errorMessage(e),true);}}
}
function createWidget(w) {
    const wrap=dom("div","widget"),caption=dom("span",null,w.label);
    let control;
    if (w.style==="Button" && !w.readOnly) {
        control=dom("button",null,w.label);
        if (w.button==="Momentary") {
            let down=false;
            const press=()=>{if (!down) {down=true;inputControl(w.id,true);}};
            const release=()=>{if (down) {down=false;inputControl(w.id,false);}};
            control.onpointerdown=e=>{if(e.button===0) {control.setPointerCapture(e.pointerId);press();}};
            control.onpointerup=control.onpointercancel=control.onlostpointercapture=release;
            control.onkeydown=e=>{if ([" ","Enter"].includes(e.key)) {e.preventDefault();press();}};
            control.onkeyup=e=>{if ([" ","Enter"].includes(e.key)) {e.preventDefault();release();}};
            control.onblur=release;
        } else control.onclick=()=>inputControl(w.id,true);
    } else if (w.style==="Led") control=dom("output","led");
    else if (w.readOnly) control=dom("output");
    else if (w.style==="Fader" || w.style==="Knob") {
        control=dom("input");control.type=w.style==="Fader"?"range":"number";
        control.min=w.min;control.max=w.max;control.step=w.integer?"1":"any";
        control.oninput=()=>{if(Number.isFinite(control.valueAsNumber)) inputControl(w.id,control.valueAsNumber);};
    } else if (w.style==="ComboBox" || w.style==="ListBox") {
        control=dom("select");if(w.style==="ListBox") control.size=3;
        control.onchange=()=>inputControl(w.id,control.value);
    } else {
        control=dom("input");control.type="text";
        control.onchange=()=>inputControl(w.id,control.value);
        control.onkeydown=e=>{if(e.key==="Enter") control.blur();};
    }
    wrap.dataset.control=w.id;
    control.setAttribute("aria-label",w.label);
    if (control.tagName!=="BUTTON") wrap.append(caption);
    wrap.append(control);
    return {wrap,control,caption,options:null};
}
function updateSimulation(next) {
    simulation=next;
    el("live-tag").classList.add("live");el("live-tag").textContent="Running";
    const controls=el("controls");
    const widgets=arr(next.widgets).filter(w=>w.style!=="None");
    if (!widgets.length) controls.replaceChildren(dom("p","hint","Running. This automation has no UCI controls."));
    for (const w of widgets) {
        let view=widgetViews.get(w.id);
        if (!view) {view=createWidget(w);widgetViews.set(w.id,view);controls.append(view.wrap);}
        const c=view.control;
        view.wrap.hidden=w.hidden;view.caption.textContent=w.label;c.disabled=w.disabled;c.setAttribute("aria-label",w.label);
        if (c.tagName==="BUTTON") {
            c.textContent=w.label;
            if (w.button!=="Trigger") c.setAttribute("aria-pressed",String(Boolean(w.boolean)));
        } else if (w.style==="Led") {c.classList.toggle("on",w.boolean);c.setAttribute("aria-label",w.label+(w.boolean?" on":" off"));}
        else if (c.tagName==="OUTPUT") c.textContent=w.text||"—";
        else if (c.tagName==="SELECT") {
            const choices=arr(w.choices),key=JSON.stringify(choices);
            if (view.options!==key) {c.replaceChildren(...choices.map(v=>option(v,v)));view.options=key;}
            c.value=w.text;
        } else if (w.style==="Fader" || w.style==="Knob") {if(c.valueAsNumber!==w.value) c.value=w.value;}
        else if (document.activeElement!==c) c.value=w.text;
    }
    const log=el("events");log.replaceChildren();
    const entries=arr(next.history);
    if (!entries.length) log.append(dom("p","hint","Waiting for an event."));
    for (const event of entries) {
        const row=dom("div","event");
        row.append(dom("span","index",String(event.number)),dom("code",null,event.name),dom("span","value",event.value));
        log.append(row);
    }
    log.scrollTop=log.scrollHeight;
}
async function run() {
    if (!ready) return;
    stopRun();
    const epoch=generation;building=true;el("run").disabled=true;info("Compiling automation…");
    try {
        const issues=await rpc("diagnose",doc);
        if (epoch!==generation) return;
        if (issues.length) {
            building=false;el("run").disabled=false;showIssues(issues);return;
        }
        const result=await rpc("run",doc);
        if (epoch!==generation) return;
        running=true;building=false;el("run").disabled=false;el("run").textContent="↻ Restart";el("stop").hidden=false;
        el("controls").replaceChildren();updateSimulation(result);watchTimers(epoch);
        info("Running locally in Lua 5.3. Test the UCI below.");
    } catch(e) {if (epoch===generation) {stopRun();info(errorMessage(e),true);}}
}

async function save(kind="save") {
    try {
        if (kind==="export") {
            const issues=await rpc("diagnose",doc);
            if (issues.length) {showIssues(issues);return false;}
        }
        const filename=await rpc(kind,doc);
        if (!filename) return false;
        if (kind==="export") {doc.revision=(doc.revision||0)+1;dirty=true;info("Exported "+filename+".");}
        else {dirty=false;info("Saved "+filename+".");}
        writeDraft();return true;
    } catch(e) {info(errorMessage(e),true);return false;}
}
async function canReplace() {
    if (!dirty) return true;
    const dialog=el("replace-dialog");
    if (dialog.open) return false;
    return new Promise(resolve=>{
        dialog.returnValue="cancel";
        dialog.addEventListener("close",async()=>{
            resolve(dialog.returnValue==="save"?await save():dialog.returnValue==="discard");
        },{once:true});
        dialog.showModal();
    });
}
async function replaceProject(kind) {
    try {
        let source;
        if (kind==="open") {source=await rpc("open");if (!source) return;}
        if (!await canReplace()) return;
        const next=kind==="example"?meta.example:(source||graph.blank());
        install(next);writeDraft();
        info(kind==="new"?"Add your first node from the library.":kind==="example"?"Example opened. Click Run to try it.":"Automation opened.");
    } catch(e) {info(errorMessage(e),true);}
}
function command(action) {
    if (!ready) return;
    if (action==="run") run();
    else if (action==="new"||action==="open"||action==="example") replaceProject(action);
    else if (action==="save"||action==="export") save(action);
    else if (action==="undo"||action==="redo") {
        if (document.activeElement?.matches("input:not([type=button]),textarea,[contenteditable=true]")) document.execCommand(action);
        else restoreHistory(action==="undo");
    }
}
window.addEventListener("studio-command",e=>command(e.detail));
for (const key of ["new","open","save","export","run","example","undo","redo"]) el(key).onclick=()=>command(key);
el("stop").onclick=()=>{stopRun();info("Stopped. Your graph is ready to edit.");};
el("first").onclick=()=>addNode("On button press");
el("search").oninput=renderPalette;
el("fit").onclick=fit;el("zoom-in").onclick=()=>zoomBy(.1);el("zoom-out").onclick=()=>zoomBy(-.1);
el("viewport").addEventListener("dragover",e=>{e.preventDefault();e.dataTransfer.dropEffect="copy";});
el("viewport").addEventListener("drop",e=>{
    e.preventDefault();const p=worldPoint(e.clientX,e.clientY);addNode(e.dataTransfer.getData("text/plain"),[p.x-55,p.y-14]);
});
el("viewport").addEventListener("pointerdown",e=>{
    if (e.target.closest(".card,.wire-hit")) return;
    activePin=null;selectNode(null);highlightPins();
});
el("title").addEventListener("focus",()=>{el("title").dataset.started="";});
el("title").addEventListener("input",()=>{
    if (!doc) return;
    if (!el("title").dataset.started) {pushHistory();el("title").dataset.started="1";}
    doc.name=el("title").value;markEdited();
});
for (const b of el("replace-dialog").querySelectorAll("button")) b.onclick=()=>el("replace-dialog").close(b.value);
window.addEventListener("keydown",e=>{
    if (!ready || el("replace-dialog").open) return;
    if (e.key==="Escape") {activePin=null;selectedWire=null;highlightPins();renderInspector();queueDrawing();info("Connection selection cleared.");return;}
    if (e.target.closest("input,textarea,select,[contenteditable=true]")) return;
    if (e.key==="Delete"||e.key==="Backspace") {if (selected||selectedWire) {e.preventDefault();removeSelection();}}
    if ((e.metaKey||e.ctrlKey)&&e.key.toLowerCase()==="z") {e.preventDefault();restoreHistory(!e.shiftKey);}
});
new ResizeObserver(()=>{if(doc) {sizeWorld();queueDrawing();}}).observe(el("viewport"));

async function boot() {
    try {
        const response=await rpc("boot");
        meta=response.meta;graph=new AutomationGraph(meta);ready=true;
        install(response.draft?.document||graph.blank(),response.draft?.dirty||false);
        renderPalette();clearPreview();
        info(response.notice || (doc.nodes.length?"Draft restored. Select a node or click Run.":"Add your first event to the empty canvas."),Boolean(response.notice));
        el("draft-status").textContent=response.draft?"Draft restored":"New automation";
        if (response.capture) {
            install(meta.example);
            selectNode("SetStatus");
            await run();
            const b=el("controls").querySelector('[data-control="StartMeeting"] button');
            if (b) await inputControl("StartMeeting",true);
            await new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve)));
            await rpc("capture");
        }
    } catch(e) {info("Could not open the editor. "+errorMessage(e),true);}
}
boot();
