// Reduce a GLB's triangle count without flattening its shading.
//
//   node tools/art/node/reduce.mjs IN.glb OUT.glb --tris 40000 [--error 0.01] [--normals 1.0]
//
// Plain edge-collapse only looks at where the surface is, so a bevelled edge
// can lose its bevel and leave one slanted normal to smear a highlight across
// a whole flat panel. This weighs each vertex's normal as well, so hard edges
// and flat faces keep their shading. Skin weights and animations ride along
// untouched. --error is the furthest the surface may move, as a fraction of
// the model's size; --normals is how much a change of normal counts against
// a collapse. Run `npm install` in this folder once first.
import { readFileSync, writeFileSync } from 'node:fs';
import { MeshoptSimplifier } from 'meshoptimizer';

const SIZE = { SCALAR: 1, VEC2: 2, VEC3: 3, VEC4: 4, MAT4: 16 };
const TYPE = {
	5120: Int8Array, 5121: Uint8Array, 5122: Int16Array,
	5123: Uint16Array, 5125: Uint32Array, 5126: Float32Array,
};

const args = process.argv.slice(2);
const option = (name, fallback) => {
	const at = args.indexOf('--' + name);
	return at < 0 ? fallback : Number(args.splice(at, 2)[1]);
};
const wanted = option('tris', 0);
const error = option('error', 0.01);
const normalWeight = option('normals', 1.0);
const [src, out] = args;
if (!src || !out || !wanted) {
	console.error('usage: reduce.mjs IN.glb OUT.glb --tris N [--error 0.01] [--normals 1.0]');
	process.exit(1);
}

const file = readFileSync(src);
const textSize = file.readUInt32LE(12);
const doc = JSON.parse(file.subarray(20, 20 + textSize).toString());
const blob = file.subarray(20 + textSize + 8);

// Every accessor as its own tightly packed array, whatever the layout was.
function read(index) {
	const a = doc.accessors[index];
	const view = doc.bufferViews[a.bufferView];
	const Kind = TYPE[a.componentType];
	const width = SIZE[a.type];
	const step = view.byteStride || width * Kind.BYTES_PER_ELEMENT;
	const start = (view.byteOffset || 0) + (a.byteOffset || 0);
	const data = new Kind(a.count * width);
	const bytes = new Uint8Array(data.buffer);
	const span = width * Kind.BYTES_PER_ELEMENT;
	for (let i = 0; i < a.count; i++) {
		bytes.set(blob.subarray(start + i * step, start + i * step + span), i * span);
	}
	return data;
}

const total = doc.meshes.flatMap((m) => m.primitives)
	.reduce((sum, p) => sum + doc.accessors[p.indices].count / 3, 0);
const share = Math.min(1, wanted / total);

await MeshoptSimplifier.ready;
const fresh = new Map();   // accessor number -> its new array
let before = 0, after = 0;
for (const mesh of doc.meshes) {
	for (const prim of mesh.primitives) {
		const indices = Uint32Array.from(read(prim.indices));
		const positions = read(prim.attributes.POSITION);
		const count = positions.length / 3;
		const normals = read(prim.attributes.NORMAL);
		const target = Math.floor(indices.length / 3 * share) * 3;
		const [kept, moved] = MeshoptSimplifier.simplifyWithAttributes(
			indices, positions, 3, normals, 3,
			[normalWeight, normalWeight, normalWeight], null, target, error);
		before += indices.length / 3; after += kept.length / 3;
		console.log(`${indices.length / 3} -> ${kept.length / 3} triangles, surface moved ${(moved * 100).toFixed(2)}%`);

		// Keep only the vertices still in use, in first-use order.
		const place = new Int32Array(count).fill(-1);
		const order = [];
		for (let i = 0; i < kept.length; i++) {
			if (place[kept[i]] < 0) { place[kept[i]] = order.length; order.push(kept[i]); }
			kept[i] = place[kept[i]];
		}
		fresh.set(prim.indices, order.length > 65535 ? kept : Uint16Array.from(kept));
		for (const number of Object.values(prim.attributes)) {
			const data = read(number);
			const width = SIZE[doc.accessors[number].type];
			const packed = new data.constructor(order.length * width);
			order.forEach((from, to) => packed.set(data.subarray(from * width, (from + 1) * width), to * width));
			fresh.set(number, packed);
		}
	}
}

// Rebuild the buffer: reduced arrays get views of their own, the rest stay.
const views = [];
const chunks = [];
const moved = new Map();
const keep = (number) => {
	if (!moved.has(number)) {
		const view = doc.bufferViews[number];
		const start = view.byteOffset || 0;
		moved.set(number, views.length);
		views.push({ ...view, byteOffset: 0 });
		chunks.push(blob.subarray(start, start + view.byteLength));
	}
	return moved.get(number);
};
doc.accessors.forEach((a, number) => {
	if (!fresh.has(number)) {
		if (a.bufferView !== undefined) a.bufferView = keep(a.bufferView);
		return;
	}
	const data = fresh.get(number);
	const width = SIZE[a.type];
	const isIndex = a.type === 'SCALAR' && doc.meshes.some((m) => m.primitives.some((p) => p.indices === number));
	a.count = data.length / width;
	a.byteOffset = 0;
	a.componentType = Number(Object.keys(TYPE).find((k) => TYPE[k] === data.constructor));
	if (a.min) {
		a.min = Array(width).fill(Infinity); a.max = Array(width).fill(-Infinity);
		for (let i = 0; i < data.length; i++) {
			a.min[i % width] = Math.min(a.min[i % width], data[i]);
			a.max[i % width] = Math.max(a.max[i % width], data[i]);
		}
	}
	a.bufferView = views.length;
	views.push({ buffer: 0, byteOffset: 0, byteLength: data.byteLength, target: isIndex ? 34963 : 34962 });
	chunks.push(new Uint8Array(data.buffer));
});
for (const image of doc.images || []) {
	if (image.bufferView !== undefined) image.bufferView = keep(image.bufferView);
}

let length = 0;
views.forEach((view, i) => {
	length += (4 - length % 4) % 4;
	view.byteOffset = length;
	length += chunks[i].byteLength;
});
length += (4 - length % 4) % 4;
const body = Buffer.alloc(length);
views.forEach((view, i) => body.set(chunks[i], view.byteOffset));
doc.bufferViews = views;
doc.buffers = [{ byteLength: length }];
let text = Buffer.from(JSON.stringify(doc));
text = Buffer.concat([text, Buffer.alloc((4 - text.length % 4) % 4, ' ')]);
const head = Buffer.alloc(12);
head.writeUInt32LE(0x46546c67, 0); head.writeUInt32LE(2, 4);
head.writeUInt32LE(12 + 8 + text.length + 8 + length, 8);
const chunk = (size, kind) => { const b = Buffer.alloc(8); b.writeUInt32LE(size, 0); b.writeUInt32LE(kind, 4); return b; };
writeFileSync(out, Buffer.concat([head, chunk(text.length, 0x4e4f534a), text, chunk(length, 0x004e4942), body]));
console.log(`${before} -> ${after} triangles in all`);
