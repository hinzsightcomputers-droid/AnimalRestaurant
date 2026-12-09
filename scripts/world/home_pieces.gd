# HomePieces: the placeholders for the regulars' house interiors (WoodPiece
# home_ ids, sized by design/interiors/parts.json), until their Meshy models
# are in. Chunky shapes in the woodland palette and each house's colors:
# Mabel's lavender and cream, Stitches' patchwork blues, Cheddar's showbiz red
# and gold. Built at the usual size, bottom at 0, front toward +z.
class_name HomePieces
extends RefCounted

const LAVENDER := Color("B9A6D6")
const PLUM := Color("6B4F7A")
const ROSE := Color("E07A8F")
const SKY := Color("8FB3D9")
const DENIM := Color("56688A")
const MUSTARD := Color("D9CF8F")
const MINT := Color("A3C9A0")
const BLUSH := Color("E6B0A0")
const VELVET := Color("B8343A")
const GOLD := Color("F2C94C")
const NIGHT := Color("2B3A5C")
const LINEN := Color("F4EFE6")
const SHADE := Color("FFE6A8")


static func build(w: WoodPiece, at: Node3D, id: String) -> void:
	match id:
		"home_rug_round":
			w._cyl(at, Vector3(0, 0.015, 0), 1.0, 1.0, 0.03, WoodPiece.SAGE).scale = Vector3(1.3, 1.0, 0.9)
			w._cyl(at, Vector3(0, 0.02, 0), 0.75, 0.75, 0.03, WoodPiece.CREAM).scale = Vector3(1.3, 1.0, 0.9)
			w._cyl(at, Vector3(0, 0.025, 0), 0.45, 0.45, 0.03, LAVENDER).scale = Vector3(1.3, 1.0, 0.9)
		"home_rug_patchwork":
			var colors := [SKY, MUSTARD, MINT, BLUSH, LAVENDER, WoodPiece.CREAM]
			for i in 4:
				for j in 3:
					w._box(at, Vector3(-0.9 + i * 0.6, 0.015, -0.53 + j * 0.53), Vector3(0.58, 0.03, 0.51), colors[(i + j * 2) % colors.size()])
		"home_rug_star":
			w._box(at, Vector3(0, 0.015, 0), Vector3(2.6, 0.03, 1.8), VELVET)
			w._box(at, Vector3(0, 0.02, 0), Vector3(2.3, 0.03, 1.5), VELVET.darkened(0.25))
			w._cyl(at, Vector3(0, 0.025, 0), 0.45, 0.45, 0.03, GOLD)
		"home_armchair_floral", "home_armchair_velvet":
			var cloth := LAVENDER if id == "home_armchair_floral" else VELVET
			var trim := WoodPiece.WARM_WOOD if id == "home_armchair_floral" else GOLD
			for x in [-0.38, 0.38]:
				for z in [-0.35, 0.35]:
					w._cyl(at, Vector3(x, 0.07, z), 0.05, 0.04, 0.14, trim)
			w._box(at, Vector3(0, 0.3, 0.05), Vector3(0.95, 0.3, 0.85), cloth)
			w._box(at, Vector3(0, 0.5, 0.12), Vector3(0.7, 0.14, 0.65), cloth.lightened(0.2))  # Cushion.
			w._box(at, Vector3(0, 0.72, -0.36), Vector3(0.95, 0.75, 0.22), cloth)  # Back.
			for x in [-0.43, 0.43]:
				w._box(at, Vector3(x, 0.55, 0.05), Vector3(0.14, 0.22, 0.85), cloth.darkened(0.08))  # Arms.
		"home_sofa_patchwork", "home_sofa_velvet":
			var velvet := id == "home_sofa_velvet"
			var cloth := VELVET if velvet else SKY
			w._box(at, Vector3(0, 0.27, 0.05), Vector3(1.9, 0.34, 0.8), cloth)
			w._box(at, Vector3(0, 0.62, -0.32), Vector3(1.9, 0.6, 0.22), cloth)
			for x in [-0.92, 0.92]:
				w._box(at, Vector3(x, 0.52, 0.05), Vector3(0.18, 0.24, 0.8), cloth.darkened(0.1))
			var patches := [MUSTARD, MINT, BLUSH] if not velvet else [GOLD, GOLD, GOLD]
			for i in 3:
				w._box(at, Vector3(-0.55 + i * 0.55, 0.5, 0.12), Vector3(0.5, 0.12, 0.55), patches[i] if not velvet else cloth.lightened(0.12))
				w._box(at, Vector3(-0.55 + i * 0.55, 0.72, -0.19), Vector3(0.32, 0.3, 0.1), patches[i])  # Pillows.
			for x in [-0.85, 0.85]:
				w._cyl(at, Vector3(x, 0.05, 0.3), 0.05, 0.04, 0.1, GOLD if velvet else WoodPiece.WOOD)
		"home_tea_table":
			w._box(at, Vector3(0, 0.39, 0), Vector3(1.0, 0.06, 0.6), WoodPiece.LIGHT_WOOD)
			for x in [-0.42, 0.42]:
				for z in [-0.22, 0.22]:
					w._cyl(at, Vector3(x, 0.18, z), 0.04, 0.035, 0.36, WoodPiece.WARM_WOOD)
		"home_floor_lamp":
			w._cyl(at, Vector3(0, 0.03, 0), 0.18, 0.2, 0.06, WoodPiece.DARK_WOOD)
			w._cyl(at, Vector3(0, 0.7, 0), 0.03, 0.03, 1.3, WoodPiece.WOOD)
			w._cyl(at, Vector3(0, 1.42, 0), 0.16, 0.24, 0.32, SHADE).material_override = WoodPiece._paint(SHADE, true)
		"home_dresser":
			w._box(at, Vector3(0, 0.4, 0), Vector3(1.4, 0.8, 0.5), WoodPiece.WARM_WOOD)
			for x in [-0.34, 0.34]:
				w._box(at, Vector3(x, 0.42, 0.25), Vector3(0.6, 0.66, 0.03), WoodPiece.LIGHT_WOOD)
				w._ball(at, Vector3(x * 0.3, 0.42, 0.28), 0.03, WoodPiece.CREAM)
			w._box(at, Vector3(0, 1.2, -0.17), Vector3(1.35, 0.8, 0.16), WoodPiece.WARM_WOOD)
			for y in [0.95, 1.3]:
				w._box(at, Vector3(0, y, -0.06), Vector3(1.3, 0.04, 0.2), WoodPiece.LIGHT_WOOD)
				for i in 4:
					w._cyl(at, Vector3(-0.45 + i * 0.3, y + 0.12, -0.12), 0.1, 0.1, 0.02, [LINEN, ROSE, LAVENDER, LINEN][i]).rotation_degrees.x = 80.0  # Plates on the rails.
			w._box(at, Vector3(0, 1.58, -0.12), Vector3(1.45, 0.05, 0.28), WoodPiece.WOOD)
		"home_fabric_shelf":
			w._box(at, Vector3(0, 0.45, -0.02), Vector3(0.9, 0.9, 0.3), WoodPiece.LIGHT_WOOD)
			var bolts := [SKY, MUSTARD, MINT, BLUSH, LAVENDER, DENIM]
			for row in 2:
				w._box(at, Vector3(0, 0.08 + row * 0.42, 0.0), Vector3(0.82, 0.03, 0.3), WoodPiece.WARM_WOOD)
				for i in 3:
					w._box(at, Vector3(-0.27 + i * 0.27, 0.24 + row * 0.42, 0.05), Vector3(0.24, 0.28, 0.22), bolts[row * 3 + i])
		"home_trophy_shelf":
			w._box(at, Vector3(0, 0.575, 0), Vector3(1.1, 1.15, 0.4), WoodPiece.DARK_WOOD)
			for y in [0.4, 0.78]:
				w._box(at, Vector3(0, y, 0.21), Vector3(1.0, 0.03, 0.02), GOLD)
			for i in 3:
				w._box(at, Vector3(-0.3 + i * 0.3, 0.55, 0.2), Vector3(0.18, 0.2, 0.03), [VELVET, PLUM, DENIM][i])  # Programmes.
			w._box(at, Vector3(0, 1.13, 0), Vector3(1.14, 0.05, 0.44), GOLD.darkened(0.2))
		"home_sewing_desk":
			w._box(at, Vector3(0, 0.72, 0), Vector3(1.3, 0.06, 0.6), WoodPiece.LIGHT_WOOD)
			w._box(at, Vector3(0.45, 0.4, 0), Vector3(0.36, 0.58, 0.55), WoodPiece.WARM_WOOD)  # Drawers.
			for z in [-0.25, 0.25]:
				w._box(at, Vector3(-0.6, 0.35, z), Vector3(0.06, 0.7, 0.06), WoodPiece.WARM_WOOD)
			w._box(at, Vector3(-0.2, 0.03, 0), Vector3(0.4, 0.06, 0.3), WoodPiece.DARK_WOOD)  # Treadle.
		"home_desk_lamp":
			w._cyl(at, Vector3(0, 0.02, 0), 0.1, 0.11, 0.04, DENIM)
			w._cyl(at, Vector3(0, 0.2, 0), 0.015, 0.015, 0.34, DENIM).rotation_degrees.z = 10.0
			w._cyl(at, Vector3(0.04, 0.37, 0.03), 0.05, 0.11, 0.14, SHADE).material_override = WoodPiece._paint(SHADE, true)
		"home_wood_chair":
			w._box(at, Vector3(0, 0.45, 0), Vector3(0.5, 0.05, 0.5), WoodPiece.LIGHT_WOOD)
			for x in [-0.21, 0.21]:
				for z in [-0.21, 0.21]:
					w._cyl(at, Vector3(x, 0.22, z), 0.03, 0.03, 0.44, WoodPiece.WARM_WOOD)
				w._box(at, Vector3(x, 0.68, -0.22), Vector3(0.05, 0.45, 0.05), WoodPiece.WARM_WOOD)
			w._box(at, Vector3(0, 0.82, -0.22), Vector3(0.5, 0.14, 0.04), WoodPiece.WARM_WOOD)
			w._box(at, Vector3(0, 0.5, 0.02), Vector3(0.42, 0.05, 0.42), MINT)  # Cushion.
		"home_quilt_bed":
			w._box(at, Vector3(0, 0.25, 0), Vector3(1.0, 0.3, 2.0), WoodPiece.WARM_WOOD)
			w._box(at, Vector3(0, 0.5, -0.94), Vector3(1.0, 0.9, 0.1), WoodPiece.WARM_WOOD)  # Headboard.
			w._box(at, Vector3(0, 0.34, 0.95), Vector3(1.0, 0.68, 0.08), WoodPiece.WARM_WOOD)  # Footboard.
			w._box(at, Vector3(0, 0.45, -0.66), Vector3(0.8, 0.14, 0.32), LINEN)  # Pillow.
			var squares := [SKY, MUSTARD, MINT, BLUSH, LAVENDER, DENIM]
			for i in 2:
				for j in 4:
					w._box(at, Vector3(-0.24 + i * 0.48, 0.44, -0.3 + j * 0.36), Vector3(0.47, 0.08, 0.35), squares[(i + j * 3) % squares.size()])
		"home_plant_pot":
			w._cyl(at, Vector3(0, 0.12, 0), 0.15, 0.11, 0.24, WoodPiece.RUST)
			w._ball(at, Vector3(0, 0.38, 0), 0.17, WoodPiece.DEEP_LEAF)
			for i in 4:
				w._ball(at, Vector3(cos(i * 1.6) * 0.1, 0.5 + (i % 2) * 0.04, sin(i * 1.6) * 0.1), 0.05, ROSE)
		"home_mug":
			w._cyl(at, Vector3(0, 0.05, 0), 0.045, 0.04, 0.1, ROSE)
		"home_wall_painting":
			w._box(at, Vector3(0, 0.35, 0), Vector3(0.9, 0.7, 0.05), WoodPiece.WARM_WOOD)
			w._box(at, Vector3(0, 0.38, 0.02), Vector3(0.76, 0.42, 0.03), Color("A9C7D9"))  # Sky.
			w._box(at, Vector3(0, 0.2, 0.025), Vector3(0.76, 0.2, 0.03), WoodPiece.MOSS)  # Hills.
			w._ball(at, Vector3(0.2, 0.42, 0.035), 0.06, WoodPiece.LANTERN)
		"home_photo_frame":
			w._box(at, Vector3(0, 0.15, 0), Vector3(0.25, 0.3, 0.03), GOLD.darkened(0.15))
			w._box(at, Vector3(0, 0.15, 0.012), Vector3(0.19, 0.24, 0.02), Color("D9C6A3"))
			w._box(at, Vector3(0, 0.08, -0.04), Vector3(0.04, 0.16, 0.04), GOLD.darkened(0.3))  # Stand.
		"home_handheld":
			w._box(at, Vector3(0, 0.015, 0), Vector3(0.18, 0.03, 0.09), Color("5B2A86"))
			w._box(at, Vector3(0, 0.032, 0), Vector3(0.08, 0.005, 0.06), Color("9BD4C8"))
		"home_window":
			w._box(at, Vector3(0, 0.6, 0), Vector3(1.0, 1.1, 0.12), WoodPiece.LIGHT_WOOD)
			w._box(at, Vector3(0, 0.62, 0.02), Vector3(0.84, 0.9, 0.1), NIGHT)
			w._box(at, Vector3(0, 0.62, 0.065), Vector3(0.05, 0.9, 0.04), WoodPiece.LIGHT_WOOD)
			w._box(at, Vector3(0, 0.62, 0.065), Vector3(0.84, 0.05, 0.04), WoodPiece.LIGHT_WOOD)
			w._box(at, Vector3(0, 0.06, 0.08), Vector3(1.1, 0.06, 0.16), WoodPiece.LIGHT_WOOD)  # Sill.
			for x in [-0.46, 0.46]:
				w._box(at, Vector3(x, 0.65, 0.09), Vector3(0.2, 1.0, 0.05), WoodPiece.CREAM)  # Curtains.
			w._box(at, Vector3(0, 1.15, 0.09), Vector3(1.1, 0.1, 0.06), WoodPiece.WARM_WOOD)  # Rail.
		"home_hearth":
			w._box(at, Vector3(0, 0.55, -0.05), Vector3(1.3, 1.1, 0.45), WoodPiece.STONE)
			w._box(at, Vector3(0, 0.38, 0.12), Vector3(0.7, 0.6, 0.2), Color("2A1A12"))  # The opening.
			w._ball(at, Vector3(0, 0.2, 0.18), 0.16, WoodPiece.ORANGE, 0.8).material_override = WoodPiece._paint(WoodPiece.ORANGE, true)
			w._box(at, Vector3(0, 1.12, 0.02), Vector3(1.45, 0.08, 0.55), WoodPiece.DARK_WOOD)  # Mantel.
			w._box(at, Vector3(0, 1.32, -0.12), Vector3(0.6, 0.36, 0.25), WoodPiece.STONE.darkened(0.1))  # Chimney breast.
			w._box(at, Vector3(0, 0.03, 0.2), Vector3(1.4, 0.06, 0.32), WoodPiece.STONE.darkened(0.15))  # Hearthstone.
			w._ball(at, Vector3(-0.42, 1.25, 0.05), 0.07, WoodPiece.MOSS)
			w._cyl(at, Vector3(0.4, 1.24, 0.08), 0.06, 0.08, 0.16, PLUM)  # A kettle.
		"home_dress_form":
			w._cyl(at, Vector3(0, 0.02, 0), 0.2, 0.22, 0.04, WoodPiece.DARK_WOOD)
			w._cyl(at, Vector3(0, 0.45, 0), 0.025, 0.025, 0.86, WoodPiece.DARK_WOOD)
			var torso := w._ball(at, Vector3(0, 1.12, 0), 0.22, LINEN, 1.9)
			torso.scale = Vector3(1.0, 1.0, 0.75)
			w._box(at, Vector3(0, 1.08, 0.13), Vector3(0.18, 0.22, 0.04), BLUSH)  # A patch pinned on.
			w._cyl(at, Vector3(0, 1.45, 0), 0.05, 0.05, 0.06, WoodPiece.DARK_WOOD)
		"home_costume_rack":
			for x in [-0.45, 0.45]:
				w._box(at, Vector3(x, 0.8, 0), Vector3(0.05, 1.6, 0.05), GOLD)
				w._box(at, Vector3(x, 0.03, 0), Vector3(0.08, 0.06, 0.45), GOLD.darkened(0.2))
			w._box(at, Vector3(0, 1.55, 0), Vector3(0.95, 0.05, 0.05), GOLD)
			var costumes := [Color("5B2A86"), VELVET, Color("3D7FD1"), GOLD.darkened(0.1)]
			for i in 4:
				w._box(at, Vector3(-0.32 + i * 0.21, 1.05, 0.0), Vector3(0.18, 0.9, 0.34), costumes[i])
			w._cyl(at, Vector3(0.3, 1.66, 0), 0.07, 0.11, 0.14, Color("1C1C24"))  # A top hat.
		_:
			w._box(at, Vector3(0, 0.5, 0), Vector3.ONE, WoodPiece.CREAM)
