// Writes data/wardrobe/<id>.json for the chef pieces tools/blender/fit_chef.py
// made (listed in design/chef/pieces/<look>.json), named from design/chef/parts.json.
//   node tools/meshy/chef_wardrobe.js
const fs = require("fs");
const path = require("path");
const ROOT = path.resolve(__dirname, "..", "..");
const parts = JSON.parse(fs.readFileSync(path.join(ROOT, "design/chef/parts.json"), "utf8")).parts;
const PIECES = path.join(ROOT, "design/chef/pieces");
const res = (file) => "res://" + (path.isAbsolute(file) ? path.relative(ROOT, file) : file).split(path.sep).join("/");
const slotName = (slot) => slot;  // The wardrobe's slots: hair, top, bottom, shoes, hat, glasses, face_accessory.
for (const file of fs.readdirSync(PIECES).filter((f) => f.endsWith(".json"))) {
	const look = file.replace(".json", "");
	const part = parts.find((p) => p.id === look) || {};
	const names = part.names || {};
	const hidesFor = part.hides || {};
	for (const piece of JSON.parse(fs.readFileSync(path.join(PIECES, file), "utf8"))) {
		const slot = piece.slot;
		const name = names[slot] ?? (part.head_slot === slot ? names.hair : undefined);  // A hat's name is under "hair" (its piece above the chin).
		if (name === false) continue;
		const item = { id: piece.id, name: piece.hat_of ? `${name} (under a hat)` : name || piece.id, slot: slotName(slot) };
		if (piece.hat_of) item.hidden = true;
		if (slot === "hair" && !piece.hat_of) item.hat_variant = piece.id + "_hat";
		item.mesh = { scene: res(piece.file) };
		item.hides = piece.hat_of ? [] : hidesFor[slot] || piece.hides;
		if (!piece.hat_of) Object.assign(item, part.extra || {});  // E.g. over_hair for goggles.
		item.made_from = `design/chef/${look}.png (Meshy, fitted by tools/blender/fit_chef.py)`;
		fs.writeFileSync(path.join(ROOT, "data/wardrobe", piece.id + ".json"), JSON.stringify(item, null, "\t") + "\n");
		console.log("wrote", piece.id, item.name, slot, item.hides.join(","));
	}
}
