class_name CharacterDB
extends RefCounted
## Static data for the playable characters (all adults) and clothing colour customization.

const ORDER := ["benny", "lou", "dana", "rico", "gwen", "jojo"]
## Ids of the retired v1 cast, mapped to their closest v2 replacement (old saves, old clients).
const LEGACY := {"dez": "lou", "margo": "gwen", "tommy": "jojo", "priya": "dana", "kofi": "rico", "ruth": "benny"}

## Stylized cast (built by blender/scripts/build_characters_v2.py). "head" = head scale baked into
## the mesh, used to place the face-expression decal.
const INFO := {
	"benny": {"name": "Benny", "tagline": "Runs the corner laundromat. Never misses a sale.", "age": 46, "hair": Color("1a120d"), "head": 1.12,
		"colors": {"top": Color("e8e4d8"), "trim": Color("2c3e66"), "bottom": Color("6b5a3e"), "shoes": Color("d9d6cf"), "extra": Color("c0392b")}},
	"lou": {"name": "Lou", "tagline": "Night-shift security guard. Mostly naps.", "age": 31, "hair": Color("8c3814"), "head": 1.16,
		"colors": {"top": Color("3f6e45"), "trim": Color("2f5535"), "bottom": Color("2b3140"), "shoes": Color("f2f2f2"), "extra": Color("3f6e45")}},
	"dana": {"name": "Dana", "tagline": "Personal trainer. Counts your reps out loud.", "age": 34, "hair": Color("120c08"), "head": 1.13,
		"colors": {"top": Color("d8572a"), "trim": Color("f5f3ee"), "bottom": Color("1f1f22"), "shoes": Color("f5f3ee"), "extra": Color("f2c230")}},
	"rico": {"name": "Rico", "tagline": "Food-truck owner. Smells like tacos.", "age": 39, "hair": Color("15100c"), "head": 1.12,
		"colors": {"top": Color("e6e3dc"), "trim": Color("d9d4c8"), "bottom": Color("3b4a5e"), "shoes": Color("4a3a2a"), "extra": Color("2f8a6e")}},
	"gwen": {"name": "Gwen", "tagline": "Retired librarian. Shushes aggressively.", "age": 63, "hair": Color("a39d94"), "head": 1.12,
		"colors": {"top": Color("8a3f5f"), "trim": Color("e8e2d2"), "bottom": Color("4a4a52"), "shoes": Color("6b4a3a"), "extra": Color("5a4a7a")}},
	"jojo": {"name": "JoJo", "tagline": "Bike courier. Brakes are optional.", "age": 26, "hair": Color("d8b25e"), "head": 1.16,
		"colors": {"top": Color("2fa0a8"), "trim": Color("f5f3ee"), "bottom": Color("1f1f22"), "shoes": Color("e84a5f"), "extra": Color("f2c230")}},
}


## A valid character id for anything a save file or a remote client sends.
static func resolve(id: String) -> String:
	if INFO.has(id):
		return id
	return LEGACY.get(id, ORDER[0])

## Curated swatches shown in the customization screen (muted, semi-realistic fabric tones).
const SWATCHES := [
	"1f1f22", "3b3a36", "6b6a66", "a9a7a1", "e6e3dc", "f5f3ee",
	"7a2630", "a8382e", "c9643a", "d6a338", "d8c25a", "8a7a3a",
	"2f6b3b", "5d7a4e", "3a5e58", "2fa0a8", "3c5a7a", "2c3e66",
	"2b3140", "5a4a7a", "6b4a7a", "8a3f5f", "6b5a3e", "4a3a2a",
]


static func display_name(id: String) -> String:
	return INFO.get(id, {}).get("name", id.capitalize())


static func colors_for(id: String, overrides: Dictionary = {}) -> Dictionary:
	var base: Dictionary = INFO[resolve(id)].colors.duplicate()
	for k in overrides.keys():
		var v = overrides[k]
		if v is String:
			v = Color(v)
		if v is Color:
			base[k] = v
	return base


static func colors_to_net(c: Dictionary) -> Dictionary:
	var r := {}
	for k in c.keys():
		r[k] = (c[k] as Color).to_html(false)
	return r


## Expand the 5 user colours to every clothing surface slot used by the character meshes.
static func surface_colors(c: Dictionary) -> Dictionary:
	var top: Color = c.top
	var trim: Color = c.trim
	var bottom: Color = c.bottom
	var shoes: Color = c.shoes
	var extra: Color = c.extra
	return {
		"Top": top, "TopTrim": trim,
		"Bottom": bottom, "BottomTrim": bottom.darkened(0.25),
		"Belt": Color("2a1d14"),
		"Shoes": shoes, "ShoesTrim": Color("e8e4da") if shoes.get_luminance() < 0.5 else Color("2a2622"),
		"Socks": Color("ebe8e2"), "SocksTrim": trim,
		"Vest": extra, "VestTrim": extra.darkened(0.3),
		"Hat": extra, "HatTrim": extra.darkened(0.25),
		"Glasses": Color("151515"), "Accent": extra, "Metal": Color("c8c8c8"),
	}
