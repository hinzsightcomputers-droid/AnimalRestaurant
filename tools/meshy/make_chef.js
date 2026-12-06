// Makes the player chef's pieces (base body, hair, clothes) with Meshy, from
// the character sheet (design/concept/Main Character/). Each piece in
// design/chef/parts.json goes through two steps:
//   1. a picture: Meshy image-to-image from the sheet (or another picture)
//      with the piece's `picture` prompt -> design/chef/<id>.png
//   2. a model: image-to-3d from that picture -> design/chef/raw/<id>.glb
// Then tools/blender/fit_chef.py fits the raw models to the shared skeleton.
//
//   node tools/meshy/make_chef.js                 every piece still missing a step
//   node tools/meshy/make_chef.js base_body       just these
//   node tools/meshy/make_chef.js --pictures      pictures only (look at them first)
//   node tools/meshy/make_chef.js --redo-picture hair_spiky   a new picture (and then model)
//
// The API key is read from %USERPROFILE%\.meshy_api_key. Task ids are kept in
// design/chef/meshy_tasks.json so a stopped run carries on instead of paying twice.
const fs = require("fs");
const path = require("path");
const os = require("os");

const ROOT = path.resolve(__dirname, "..", "..");
const CHEF = path.join(ROOT, "design", "chef");
const PARTS = path.join(CHEF, "parts.json");
const TASKS = path.join(CHEF, "meshy_tasks.json");
const API = "https://api.meshy.ai/openapi/v1";
const PARALLEL = 4;

const KEY = fs.readFileSync(path.join(os.homedir(), ".meshy_api_key"), "utf8").trim();
const tasks = fs.existsSync(TASKS) ? JSON.parse(fs.readFileSync(TASKS, "utf8")) : {};
const saveTasks = () => fs.writeFileSync(TASKS, JSON.stringify(tasks, null, "\t") + "\n");
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function call(method, url, body) {
	for (let attempt = 0; ; attempt++) {
		const res = await fetch(url, {
			method,
			headers: { Authorization: `Bearer ${KEY}`, "Content-Type": "application/json" },
			body: body ? JSON.stringify(body) : undefined,
		});
		const text = await res.text();
		if (res.ok) return JSON.parse(text);
		if (attempt < 4 && (res.status === 429 || res.status >= 500)) {
			await sleep(5000 * (attempt + 1));
			continue;
		}
		throw new Error(`${method} ${url} -> ${res.status} ${text.slice(0, 400)}`);
	}
}

function dataUri(file) {
	const ext = path.extname(file).slice(1).toLowerCase().replace("jpg", "jpeg");
	return `data:image/${ext};base64,${fs.readFileSync(file).toString("base64")}`;
}

async function download(url, file) {
	const res = await fetch(url);
	if (!res.ok) throw new Error(`download ${url} -> ${res.status}`);
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, Buffer.from(await res.arrayBuffer()));
}

async function wait(endpoint, id, label) {
	for (;;) {
		const task = await call("GET", `${API}/${endpoint}/${id}`);
		if (task.status === "SUCCEEDED") return task;
		if (task.status === "FAILED" || task.status === "CANCELED")
			throw new Error(`${label}: ${task.status} ${JSON.stringify(task.task_error)}`);
		await sleep(8000);
	}
}

// Step 1: the picture.
async function picture(part) {
	const out = path.join(CHEF, `${part.id}.png`);
	const record = (tasks[part.id] ??= {});
	if (fs.existsSync(out) && !record.redo_picture) return out;
	if (!record.picture_task || record.redo_picture) {
		const refs = (part.from ?? ["design/concept/Main Character/Dinner time character sheet.png"]).map((f) => dataUri(path.join(ROOT, f)));
		const task = await call("POST", `${API}/image-to-image`, {
			ai_model: part.image_model ?? "nano-banana-pro",
			prompt: part.picture,
			reference_image_urls: refs,
		});
		record.picture_task = task.result;
		delete record.redo_picture;
		delete record.model_task;
		saveTasks();
		console.log(`${part.id}: picture task ${task.result}`);
	}
	const done = await wait("image-to-image", record.picture_task, part.id);
	await download(done.image_urls[0], out);
	if (fs.existsSync(path.join(CHEF, "raw", `${part.id}.glb`))) fs.unlinkSync(path.join(CHEF, "raw", `${part.id}.glb`));
	console.log(`${part.id}: picture saved`);
	return out;
}

// Step 2: the model.
async function model(part, pictureFile) {
	const out = path.join(CHEF, "raw", `${part.id}.glb`);
	const record = (tasks[part.id] ??= {});
	if (fs.existsSync(out)) return;
	if (!record.model_task) {
		const body = {
			image_url: dataUri(pictureFile),
			ai_model: "latest",
			should_texture: part.texture !== false,
			texture_resolution: "2k",
			enable_pbr: false,
			should_remesh: true,
			topology: "triangle",
			target_polycount: part.polycount ?? 12000,
			target_formats: ["glb"],
		};
		if (part.pose) body.pose_mode = part.pose;
		const task = await call("POST", `${API}/image-to-3d`, body);
		record.model_task = task.result;
		saveTasks();
		console.log(`${part.id}: model task ${task.result}`);
	}
	const done = await wait("image-to-3d", record.model_task, part.id);
	await download(done.model_urls.glb, out);
	if (done.thumbnail_url) await download(done.thumbnail_url, path.join(CHEF, "previews", `${part.id}.png`));
	record.credits = done.consumed_credits;
	saveTasks();
	console.log(`${part.id}: model saved`);
}

async function main() {
	const args = process.argv.slice(2);
	const picturesOnly = args.includes("--pictures");
	const redo = args.includes("--redo-picture");
	const ids = args.filter((a) => !a.startsWith("--"));
	const parts = JSON.parse(fs.readFileSync(PARTS, "utf8")).parts.filter((p) => ids.length === 0 || ids.includes(p.id));
	if (redo) for (const p of parts) (tasks[p.id] ??= {}).redo_picture = true;
	const queue = [...parts];
	let failed = 0;
	await Promise.all(Array.from({ length: PARALLEL }, async () => {
		while (queue.length) {
			const part = queue.shift();
			try {
				const pic = await picture(part);
				if (!picturesOnly) await model(part, pic);
			} catch (e) {
				failed++;
				console.error(`${part.id}: ${e.message}`);
			}
		}
	}));
	console.log(failed ? `${failed} failed` : "all done");
}

main();
