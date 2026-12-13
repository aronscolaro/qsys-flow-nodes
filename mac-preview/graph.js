"use strict";

class AutomationGraph {
    constructor(meta) {
        this.ops = new Map(meta.catalog.map(op => [op.name, op]));
        this.properties = meta.properties;
        this.accepts = meta.accepts;
    }

    blank() {
        return {format: "FlowNodes/1", name: "Untitled automation", revision: 0, nodes: []};
    }

    normalize(source) {
        const doc = JSON.parse(JSON.stringify(source));
        doc.nodes = Array.isArray(doc.nodes) ? doc.nodes : [];
        for (const n of doc.nodes) {
            n.fields = {...n.fields};
            n.inputs = {...n.inputs};
        }
        return doc;
    }

    value(n, key) {
        return n.fields[key] ?? this.properties[key].default;
    }

    add(doc, op, x, y) {
        const node = {id: "n-" + (crypto.randomUUID ? crypto.randomUUID() : Date.now().toString(36)+"-"+Math.random().toString(36).slice(2)), op, x, y, fields: {}, inputs: {}};
        if (["On button press", "Show message", "UCI control"].includes(op)) {
            const used = new Set(doc.nodes.filter(n => ["On button press", "Show message", "UCI control"].includes(n.op))
                .map(n => this.value(n, n.op === "Show message" ? "Display ID" : "Control ID")));
            const isDisplay = op === "Show message";
            const prefix = isDisplay ? "Status" : "Button";
            let id = prefix, suffix = 1;
            while (used.has(id)) id = prefix + (++suffix);
            node.fields[isDisplay ? "Display ID" : "Control ID"] = id;
            node.fields.Caption = isDisplay ? id : (op === "On button press" && suffix === 1 ? "Start" : id);
            node.fields["Panel order"] = doc.nodes.length + 1;
        }
        doc.nodes.push(node);
        return node;
    }

    summary(n) {
        if (n.op === "On button press" || n.op === "UCI control") return this.value(n,"Caption") || this.value(n,"Control ID");
        if (n.op === "Show message") return this.value(n,"Message");
        if (n.op === "Call API") return this.value(n,"API preset") === "Custom" ? this.value(n,"API name") : this.value(n,"API preset");
        const first = this.ops.get(n.op).fields[0];
        return first ? String(this.value(n,first)) : "";
    }

    ports(n) {
        const d = this.ops.get(n.op);
        const ports = Array.from(d.ports, p => ({
            node: n.id, pin: p.key, label: p.label, want: p.kind, slot: true, optional: p.optional, blocked: p.blocked,
            side: p.kind === "statement" ? "out" : "in", exec: p.kind === "statement"
        }));
        if (d.kind === "statement" || d.kind === "call") {
            ports.unshift({node:n.id, pin:"entry", label:"Run", side:"in", slot:false, exec:true});
        }
        if (d.kind !== "statement") {
            ports.push({node:n.id, pin:"result", label:"Result", side:"out", slot:false, exec:false});
        }
        return ports;
    }

    port(doc, id, pin) {
        const n = doc.nodes.find(n => n.id === id);
        return n && this.ports(n).find(p => p.pin === pin);
    }

    endpoints(doc, a, b) {
        if (!a || !b || a.node === b.node || a.slot === b.slot || a.side === b.side || a.exec !== b.exec) return null;
        const slot = a.slot ? a : b;
        const source = a.slot ? b : a;
        const node = doc.nodes.find(n => n.id === source.node);
        if (!node || !this.accepts[slot.want]?.[this.ops.get(node.op).kind]) return null;
        return {slot, source, problem: slot.blocked?.[node.op]};
    }

    relation(doc, a, b) {
        const ends = this.endpoints(doc, a, b);
        return ends && !ends.problem ? ends : null;
    }

    wire(doc, a, b) {
        const relation = this.endpoints(doc, a, b);
        if (!relation) throw Error("Choose a compatible pin on a different node.");
        if (relation.problem) throw Error(relation.problem);
        const {slot, source} = relation;
        const byId = new Map(doc.nodes.map(n => [n.id,n]));
        const seen = new Set(), queue = [source.node];
        while (queue.length) {
            const id = queue.pop();
            if (id === slot.node) throw Error("That wire would create a cycle. Use a loop node for repetition.");
            if (seen.has(id)) continue;
            seen.add(id);
            queue.push(...Object.values(byId.get(id).inputs));
        }
        byId.get(slot.node).inputs[slot.pin] = source.node;
        return relation;
    }

    edges(doc) {
        const edges = [];
        for (const n of doc.nodes) {
            for (const [pin, id] of Object.entries(n.inputs)) {
                const slot = this.port(doc,n.id,pin);
                if (!slot) continue;
                const source = this.port(doc,id,slot.exec ? "entry" : "result");
                if (source) edges.push({slot,source});
            }
        }
        return edges;
    }

    remove(doc,id) {
        doc.nodes = doc.nodes.filter(n => n.id !== id);
        for (const node of doc.nodes) {
            for (const [pin,from] of Object.entries(node.inputs)) if (from === id) delete node.inputs[pin];
        }
    }
}
