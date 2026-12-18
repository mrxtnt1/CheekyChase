class_name ArenaMaterials
extends RefCounted
## Maps the material names authored by blender/scripts/build_arena.py to stylised, texture-free
## materials (procedural shaders that run on both Forward+ and the WebGL2 Compatibility renderer).

const SURFACE := "res://shaders/arena_surface.gdshader"

## name: [pattern, colour_a, colour_b, cell, joint, variation, roughness, metallic, bump, grime]
## patterns: 0 plain, 1 brick, 2 tiles, 3 planks, 4 ribs, 5 grass, 6 speckle, 7 turf, 8 checker, 9 radial, 10 stucco
const S := {
	# --- exterior walls
	"plaster_cream": [10, Color(0.93, 0.85, 0.68), Color(0.8, 0.7, 0.55), Vector2(1, 1), 0.0, 0.07, 0.9, 0.0, 1.0, 0.9],
	"plaster_terracotta": [10, Color(0.86, 0.52, 0.34), Color(0.7, 0.4, 0.25), Vector2(1, 1), 0.0, 0.07, 0.9, 0.0, 1.0, 0.8],
	"plaster_orange": [10, Color(0.96, 0.55, 0.22), Color(0.8, 0.4, 0.15), Vector2(1, 1), 0.0, 0.07, 0.88, 0.0, 1.0, 0.9],
	"plaster_teal": [10, Color(0.27, 0.58, 0.56), Color(0.2, 0.45, 0.43), Vector2(1, 1), 0.0, 0.07, 0.88, 0.0, 1.0, 0.9],
	"plaster_white": [10, Color(0.93, 0.92, 0.88), Color(0.8, 0.8, 0.76), Vector2(1, 1), 0.0, 0.05, 0.88, 0.0, 1.0, 0.7],
	"brick_red": [1, Color(0.68, 0.32, 0.22), Color(0.8, 0.75, 0.67), Vector2(0.4, 0.13), 0.014, 0.12, 0.9, 0.0, 1.0, 0.8],
	"brick_tan": [1, Color(0.82, 0.62, 0.44), Color(0.86, 0.8, 0.7), Vector2(0.4, 0.13), 0.014, 0.1, 0.9, 0.0, 1.0, 0.8],
	"block_wall": [1, Color(0.8, 0.79, 0.75), Color(0.68, 0.67, 0.64), Vector2(0.4, 0.2), 0.012, 0.05, 0.9, 0.0, 1.0, 0.4],
	"trim_white": [0, Color(0.95, 0.94, 0.9), Color(0.8, 0.8, 0.8), Vector2(1, 1), 0.0, 0.03, 0.55, 0.0, 0.5, 0.3],
	"stone": [6, Color(0.72, 0.7, 0.65), Color(0.55, 0.53, 0.5), Vector2(0.05, 0.25), 0.0, 0.08, 0.85, 0.0, 1.0, 0.6],
	"stone_light": [0, Color(0.86, 0.84, 0.79), Color(0.7, 0.7, 0.7), Vector2(1, 1), 0.0, 0.06, 0.8, 0.0, 1.0, 0.5],
	"stone_dark": [6, Color(0.24, 0.24, 0.26), Color(0.5, 0.5, 0.5), Vector2(0.03, 0.3), 0.0, 0.05, 0.35, 0.0, 0.5, 0.0],
	"concrete": [10, Color(0.71, 0.7, 0.67), Color(0.6, 0.6, 0.58), Vector2(1, 1), 0.0, 0.08, 0.92, 0.0, 1.0, 0.8],
	"concrete_light": [2, Color(0.82, 0.8, 0.76), Color(0.7, 0.68, 0.65), Vector2(1.2, 0.42), 0.01, 0.05, 0.9, 0.0, 1.0, 0.7],
	"roof_membrane": [6, Color(0.5, 0.5, 0.52), Color(0.62, 0.62, 0.64), Vector2(0.04, 0.3), 0.0, 0.06, 0.95, 0.0, 0.5, 0.0],
	"stair_tread": [6, Color(0.74, 0.72, 0.68), Color(0.56, 0.56, 0.56), Vector2(0.05, 0.2), 0.0, 0.05, 0.85, 0.0, 1.0, 0.0],
	"stair_riser": [0, Color(0.86, 0.84, 0.79), Color(0.7, 0.7, 0.7), Vector2(1, 1), 0.0, 0.04, 0.85, 0.0, 0.5, 0.0],
	"ceiling_ext": [0, Color(0.94, 0.93, 0.89), Color(0.8, 0.8, 0.8), Vector2(1, 1), 0.0, 0.03, 0.9, 0.0, 0.3, 0.0],
	"ceiling_tile": [2, Color(0.95, 0.94, 0.91), Color(0.78, 0.78, 0.76), Vector2(0.6, 0.6), 0.012, 0.02, 0.9, 0.0, 0.6, 0.0],
	"terracotta": [10, Color(0.8, 0.44, 0.28), Color(0.6, 0.3, 0.2), Vector2(1, 1), 0.0, 0.07, 0.9, 0.0, 1.0, 0.6],
	# --- ground
	"paving_slab": [2, Color(0.79, 0.77, 0.72), Color(0.6, 0.58, 0.55), Vector2(0.9, 0.9), 0.012, 0.06, 0.9, 0.0, 1.0, 0.0],
	"paving_red": [1, Color(0.74, 0.43, 0.33), Color(0.63, 0.57, 0.5), Vector2(0.24, 0.12), 0.008, 0.14, 0.9, 0.0, 1.0, 0.0],
	"paving": [1, Color(0.84, 0.78, 0.67), Color(0.66, 0.61, 0.55), Vector2(0.4, 0.2), 0.01, 0.1, 0.9, 0.0, 1.0, 0.0],
	"paving_plaza": [9, Color(0.88, 0.8, 0.66), Color(0.63, 0.58, 0.51), Vector2(0.6, 0.6), 0.014, 0.1, 0.88, 0.0, 1.0, 0.0],
	"pool_tile": [2, Color(0.36, 0.68, 0.76), Color(0.86, 0.9, 0.9), Vector2(0.15, 0.15), 0.006, 0.06, 0.25, 0.0, 0.6, 0.0],
	"asphalt": [6, Color(0.3, 0.31, 0.32), Color(0.55, 0.55, 0.55), Vector2(0.03, 0.2), 0.0, 0.05, 0.95, 0.0, 0.6, 0.0],
	"court_green": [0, Color(0.32, 0.56, 0.42), Color(0.3, 0.5, 0.4), Vector2(1, 1), 0.0, 0.05, 0.75, 0.0, 0.4, 0.0],
	"court_blue": [0, Color(0.22, 0.43, 0.68), Color(0.2, 0.4, 0.6), Vector2(1, 1), 0.0, 0.05, 0.72, 0.0, 0.4, 0.0],
	"court_orange": [0, Color(0.94, 0.52, 0.21), Color(0.9, 0.5, 0.2), Vector2(1, 1), 0.0, 0.04, 0.72, 0.0, 0.4, 0.0],
	"turf": [7, Color(0.36, 0.62, 0.23), Color(0.27, 0.51, 0.17), Vector2(2.5, 0), 0.0, 0.06, 0.95, 0.0, 1.0, 0.0],
	"grass": [5, Color(0.47, 0.67, 0.26), Color(0.33, 0.53, 0.18), Vector2(1, 1), 0.0, 0.1, 0.95, 0.0, 1.0, 0.0],
	"bd_grass": [5, Color(0.44, 0.6, 0.27), Color(0.31, 0.46, 0.2), Vector2(1, 1), 0.0, 0.1, 0.95, 0.0, 0.5, 0.0],
	"soil": [6, Color(0.34, 0.24, 0.16), Color(0.24, 0.17, 0.11), Vector2(0.03, 0.4), 0.0, 0.08, 0.95, 0.0, 1.0, 0.0],
	"chess_dark": [0, Color(0.25, 0.23, 0.23), Color(0.2, 0.2, 0.2), Vector2(1, 1), 0.0, 0.03, 0.55, 0.0, 0.3, 0.0],
	"chess_light": [0, Color(0.92, 0.88, 0.8), Color(0.8, 0.8, 0.8), Vector2(1, 1), 0.0, 0.03, 0.55, 0.0, 0.3, 0.0],
	"paint_white": [0, Color(0.96, 0.96, 0.94), Color(0.9, 0.9, 0.9), Vector2(1, 1), 0.0, 0.03, 0.6, 0.0, 0.2, 0.0],
	"paint_yellow": [0, Color(0.97, 0.79, 0.2), Color(0.9, 0.7, 0.2), Vector2(1, 1), 0.0, 0.03, 0.6, 0.0, 0.2, 0.0],
	"paint_orange": [0, Color(0.96, 0.46, 0.13), Color(0.9, 0.4, 0.1), Vector2(1, 1), 0.0, 0.03, 0.6, 0.0, 0.2, 0.0],
	# --- wood
	"wood_bench": [3, Color(0.74, 0.5, 0.29), Color(0.4, 0.26, 0.15), Vector2(3.0, 0.16), 0.004, 0.1, 0.7, 0.0, 1.0, 0.0],
	"wood_deck": [3, Color(0.68, 0.47, 0.3), Color(0.3, 0.2, 0.12), Vector2(2.4, 0.14), 0.008, 0.12, 0.75, 0.0, 1.0, 0.0],
	"wood_dark": [3, Color(0.38, 0.23, 0.14), Color(0.2, 0.12, 0.07), Vector2(1.5, 0.12), 0.003, 0.08, 0.6, 0.0, 1.0, 0.0],
	"wood_light": [3, Color(0.84, 0.66, 0.45), Color(0.5, 0.36, 0.22), Vector2(1.5, 0.12), 0.003, 0.08, 0.6, 0.0, 1.0, 0.0],
	"wood_panel": [3, Color(0.64, 0.43, 0.27), Color(0.35, 0.22, 0.13), Vector2(2.4, 0.12), 0.004, 0.08, 0.6, 0.0, 1.0, 0.0],
	"wood_rail": [0, Color(0.56, 0.37, 0.21), Color(0.5, 0.3, 0.2), Vector2(1, 1), 0.0, 0.05, 0.5, 0.0, 0.3, 0.0],
	"wood_stage": [3, Color(0.46, 0.31, 0.2), Color(0.25, 0.16, 0.1), Vector2(2.0, 0.15), 0.004, 0.08, 0.55, 0.0, 1.0, 0.0],
	"wood_painted_green": [3, Color(0.26, 0.46, 0.33), Color(0.18, 0.3, 0.22), Vector2(3.0, 0.1), 0.004, 0.06, 0.8, 0.0, 1.0, 0.4],
	"planter_wood": [3, Color(0.6, 0.42, 0.28), Color(0.35, 0.24, 0.15), Vector2(2.0, 0.12), 0.005, 0.1, 0.85, 0.0, 1.0, 0.5],
	"floor_wood": [3, Color(0.8, 0.58, 0.35), Color(0.45, 0.3, 0.17), Vector2(1.4, 0.14), 0.004, 0.1, 0.5, 0.0, 1.0, 0.0],
	"floor_wood_dark": [3, Color(0.52, 0.33, 0.21), Color(0.28, 0.17, 0.1), Vector2(1.2, 0.12), 0.004, 0.1, 0.45, 0.0, 1.0, 0.0],
	"bark": [4, Color(0.4, 0.29, 0.2), Color(0.24, 0.16, 0.1), Vector2(0.05, 0), 0.0, 0.1, 0.95, 0.0, 1.0, 0.0],
	"palm_trunk": [4, Color(0.64, 0.52, 0.37), Color(0.42, 0.32, 0.22), Vector2(0, 0.12), 0.0, 0.1, 0.95, 0.0, 1.0, 0.0],
	"coconut": [0, Color(0.38, 0.25, 0.14), Color(0.3, 0.2, 0.1), Vector2(1, 1), 0.0, 0.08, 0.8, 0.0, 0.5, 0.0],
	# --- interiors
	"interior_cream": [10, Color(0.96, 0.91, 0.79), Color(0.8, 0.75, 0.65), Vector2(1, 1), 0.0, 0.04, 0.9, 0.0, 0.6, 0.0],
	"interior_white": [10, Color(0.94, 0.93, 0.89), Color(0.8, 0.8, 0.78), Vector2(1, 1), 0.0, 0.04, 0.9, 0.0, 0.6, 0.0],
	"interior_mint": [10, Color(0.74, 0.89, 0.81), Color(0.6, 0.75, 0.7), Vector2(1, 1), 0.0, 0.04, 0.9, 0.0, 0.6, 0.0],
	"interior_mauve": [10, Color(0.8, 0.64, 0.74), Color(0.65, 0.5, 0.6), Vector2(1, 1), 0.0, 0.04, 0.9, 0.0, 0.6, 0.0],
	"tile_wall": [2, Color(0.91, 0.94, 0.89), Color(0.74, 0.76, 0.73), Vector2(0.15, 0.15), 0.004, 0.04, 0.32, 0.0, 0.8, 0.0],
	"wainscot_teal": [0, Color(0.24, 0.51, 0.51), Color(0.2, 0.4, 0.4), Vector2(1, 1), 0.0, 0.04, 0.5, 0.0, 0.3, 0.0],
	"floor_checker": [8, Color(0.93, 0.89, 0.8), Color(0.26, 0.53, 0.51), Vector2(0.4, 0.4), 0.006, 0.03, 0.38, 0.0, 0.6, 0.0],
	"floor_terrazzo": [6, Color(0.87, 0.84, 0.77), Color(0.45, 0.5, 0.56), Vector2(0.03, 0.18), 0.0, 0.04, 0.32, 0.0, 0.4, 0.0],
	"floor_concrete": [10, Color(0.63, 0.63, 0.61), Color(0.5, 0.5, 0.5), Vector2(1, 1), 0.0, 0.08, 0.8, 0.0, 0.6, 0.0],
	"floor_terracotta": [2, Color(0.84, 0.5, 0.33), Color(0.7, 0.62, 0.55), Vector2(0.3, 0.3), 0.008, 0.1, 0.7, 0.0, 1.0, 0.0],
	"carpet_rug": [6, Color(0.62, 0.2, 0.24), Color(0.85, 0.62, 0.3), Vector2(0.05, 0.12), 0.0, 0.05, 1.0, 0.0, 0.4, 0.0],
	"board_green": [0, Color(0.16, 0.33, 0.25), Color(0.1, 0.2, 0.15), Vector2(1, 1), 0.0, 0.05, 0.8, 0.0, 0.4, 0.0],
	"cardboard": [4, Color(0.74, 0.56, 0.36), Color(0.66, 0.49, 0.3), Vector2(0, 0.012), 0.0, 0.08, 0.95, 0.0, 0.3, 0.0],
	"cork": [6, Color(0.73, 0.56, 0.36), Color(0.5, 0.36, 0.22), Vector2(0.01, 0.5), 0.0, 0.05, 0.95, 0.0, 0.6, 0.0],
	"paper": [0, Color(0.97, 0.96, 0.93), Color(0.9, 0.9, 0.9), Vector2(1, 1), 0.0, 0.02, 0.9, 0.0, 0.0, 0.0],
	"paper_yellow": [0, Color(0.99, 0.92, 0.56), Color(0.9, 0.9, 0.5), Vector2(1, 1), 0.0, 0.02, 0.9, 0.0, 0.0, 0.0],
	"paper_pink": [0, Color(0.99, 0.76, 0.81), Color(0.9, 0.7, 0.75), Vector2(1, 1), 0.0, 0.02, 0.9, 0.0, 0.0, 0.0],
	"blinds": [4, Color(0.93, 0.88, 0.75), Color(0.72, 0.67, 0.57), Vector2(0, 0.05), 0.0, 0.03, 0.75, 0.0, 1.0, 0.0],
	"kiosk_dark": [0, Color(0.13, 0.13, 0.14), Color(0.1, 0.1, 0.1), Vector2(1, 1), 0.0, 0.03, 0.6, 0.0, 0.2, 0.0],
	"sign_white": [0, Color(0.96, 0.95, 0.91), Color(0.9, 0.9, 0.9), Vector2(1, 1), 0.0, 0.02, 0.6, 0.0, 0.2, 0.0],
	# --- plastics / fabrics
	"plastic_white": [0, Color(0.93, 0.93, 0.91), Color(0.9, 0.9, 0.9), Vector2(1, 1), 0.0, 0.03, 0.42, 0.0, 0.2, 0.0],
	"plastic_black": [0, Color(0.08, 0.08, 0.09), Color(0.1, 0.1, 0.1), Vector2(1, 1), 0.0, 0.03, 0.45, 0.0, 0.2, 0.0],
	"plastic_grey": [0, Color(0.6, 0.6, 0.6), Color(0.5, 0.5, 0.5), Vector2(1, 1), 0.0, 0.03, 0.45, 0.0, 0.2, 0.0],
	"plastic_red": [0, Color(0.87, 0.2, 0.17), Color(0.8, 0.2, 0.15), Vector2(1, 1), 0.0, 0.03, 0.42, 0.0, 0.2, 0.0],
	"plastic_blue": [0, Color(0.18, 0.39, 0.8), Color(0.15, 0.35, 0.7), Vector2(1, 1), 0.0, 0.03, 0.42, 0.0, 0.2, 0.0],
	"plastic_yellow": [0, Color(0.98, 0.79, 0.15), Color(0.9, 0.7, 0.1), Vector2(1, 1), 0.0, 0.03, 0.42, 0.0, 0.2, 0.0],
	"plastic_green": [0, Color(0.25, 0.66, 0.3), Color(0.2, 0.6, 0.25), Vector2(1, 1), 0.0, 0.03, 0.42, 0.0, 0.2, 0.0],
	"plastic_orange": [0, Color(0.97, 0.5, 0.15), Color(0.9, 0.45, 0.1), Vector2(1, 1), 0.0, 0.03, 0.42, 0.0, 0.2, 0.0],
	"plastic_teal": [0, Color(0.18, 0.61, 0.6), Color(0.15, 0.55, 0.55), Vector2(1, 1), 0.0, 0.03, 0.42, 0.0, 0.2, 0.0],
	"fabric_red": [10, Color(0.76, 0.2, 0.18), Color(0.6, 0.15, 0.12), Vector2(1, 1), 0.0, 0.08, 1.0, 0.0, 1.0, 0.0],
	"fabric_blue": [10, Color(0.21, 0.33, 0.63), Color(0.15, 0.25, 0.5), Vector2(1, 1), 0.0, 0.08, 1.0, 0.0, 1.0, 0.0],
	"fabric_teal": [10, Color(0.2, 0.56, 0.56), Color(0.15, 0.45, 0.45), Vector2(1, 1), 0.0, 0.08, 1.0, 0.0, 1.0, 0.0],
	"fabric_mustard": [10, Color(0.9, 0.67, 0.2), Color(0.75, 0.55, 0.15), Vector2(1, 1), 0.0, 0.08, 1.0, 0.0, 1.0, 0.0],
	"fabric_cream": [10, Color(0.95, 0.91, 0.81), Color(0.85, 0.8, 0.7), Vector2(1, 1), 0.0, 0.05, 1.0, 0.0, 1.0, 0.0],
	"fabric_orange": [10, Color(0.96, 0.46, 0.1), Color(0.85, 0.4, 0.08), Vector2(1, 1), 0.0, 0.05, 1.0, 0.0, 1.0, 0.0],
	"felt_green": [10, Color(0.12, 0.46, 0.26), Color(0.1, 0.4, 0.2), Vector2(1, 1), 0.0, 0.04, 1.0, 0.0, 0.6, 0.0],
	"table_blue": [0, Color(0.12, 0.31, 0.56), Color(0.1, 0.3, 0.5), Vector2(1, 1), 0.0, 0.03, 0.4, 0.0, 0.2, 0.0],
	"table_green": [0, Color(0.15, 0.43, 0.3), Color(0.1, 0.4, 0.25), Vector2(1, 1), 0.0, 0.03, 0.45, 0.0, 0.2, 0.0],
	"food_orange": [10, Color(0.95, 0.55, 0.2), Color(0.8, 0.4, 0.1), Vector2(1, 1), 0.0, 0.2, 0.6, 0.0, 1.0, 0.0],
	"food_green": [10, Color(0.45, 0.68, 0.25), Color(0.3, 0.5, 0.2), Vector2(1, 1), 0.0, 0.2, 0.6, 0.0, 1.0, 0.0],
	"food_cream": [10, Color(0.96, 0.88, 0.62), Color(0.8, 0.7, 0.5), Vector2(1, 1), 0.0, 0.2, 0.6, 0.0, 1.0, 0.0],
	"food_red": [10, Color(0.78, 0.22, 0.15), Color(0.6, 0.15, 0.1), Vector2(1, 1), 0.0, 0.2, 0.6, 0.0, 1.0, 0.0],
	"flower_pink": [0, Color(0.96, 0.46, 0.66), Color(0.9, 0.4, 0.6), Vector2(1, 1), 0.0, 0.1, 0.8, 0.0, 0.2, 0.0],
	"flower_yellow": [0, Color(0.99, 0.86, 0.26), Color(0.9, 0.8, 0.2), Vector2(1, 1), 0.0, 0.1, 0.8, 0.0, 0.2, 0.0],
	"rubber_black": [0, Color(0.06, 0.06, 0.06), Color(0.05, 0.05, 0.05), Vector2(1, 1), 0.0, 0.03, 0.9, 0.0, 0.2, 0.0],
	"ball_orange": [0, Color(0.9, 0.43, 0.12), Color(0.8, 0.4, 0.1), Vector2(1, 1), 0.0, 0.05, 0.7, 0.0, 0.5, 0.0],
	"backboard": [0, Color(0.96, 0.96, 0.94), Color(0.9, 0.9, 0.9), Vector2(1, 1), 0.0, 0.02, 0.3, 0.0, 0.2, 0.0],
	# --- metals
	"metal_dark": [0, Color(0.15, 0.16, 0.17), Color(0.1, 0.1, 0.1), Vector2(1, 1), 0.0, 0.05, 0.45, 0.7, 0.3, 0.0],
	"metal_galv": [0, Color(0.67, 0.69, 0.71), Color(0.6, 0.6, 0.6), Vector2(1, 1), 0.0, 0.08, 0.38, 0.85, 0.3, 0.0],
	"metal_alu": [0, Color(0.79, 0.8, 0.81), Color(0.7, 0.7, 0.7), Vector2(1, 1), 0.0, 0.05, 0.3, 0.9, 0.2, 0.0],
	"metal_white": [0, Color(0.91, 0.91, 0.89), Color(0.8, 0.8, 0.8), Vector2(1, 1), 0.0, 0.03, 0.4, 0.2, 0.2, 0.3],
	"metal_green": [0, Color(0.18, 0.37, 0.29), Color(0.15, 0.3, 0.25), Vector2(1, 1), 0.0, 0.05, 0.45, 0.5, 0.3, 0.0],
	"metal_orange": [0, Color(0.93, 0.46, 0.13), Color(0.8, 0.4, 0.1), Vector2(1, 1), 0.0, 0.05, 0.45, 0.4, 0.3, 0.0],
	"copper": [0, Color(0.82, 0.47, 0.29), Color(0.7, 0.4, 0.25), Vector2(1, 1), 0.0, 0.05, 0.3, 0.95, 0.2, 0.0],
	"gold": [0, Color(1.0, 0.79, 0.32), Color(0.9, 0.7, 0.3), Vector2(1, 1), 0.0, 0.03, 0.22, 1.0, 0.2, 0.0],
	"hoop_orange": [0, Color(0.96, 0.39, 0.09), Color(0.9, 0.35, 0.08), Vector2(1, 1), 0.0, 0.03, 0.4, 0.5, 0.2, 0.0],
	"glass_green": [0, Color(0.2, 0.5, 0.26), Color(0.2, 0.4, 0.2), Vector2(1, 1), 0.0, 0.03, 0.1, 0.0, 0.0, 0.0],
	"glass_amber": [0, Color(0.72, 0.42, 0.12), Color(0.6, 0.35, 0.1), Vector2(1, 1), 0.0, 0.03, 0.1, 0.0, 0.0, 0.0],
	# --- backdrop
	"bd_wall_a": [10, Color(0.91, 0.79, 0.63), Color(0.8, 0.7, 0.55), Vector2(1, 1), 0.0, 0.05, 0.9, 0.0, 0.3, 0.0],
	"bd_wall_b": [10, Color(0.78, 0.87, 0.83), Color(0.7, 0.8, 0.75), Vector2(1, 1), 0.0, 0.05, 0.9, 0.0, 0.3, 0.0],
	"bd_wall_c": [10, Color(0.93, 0.73, 0.67), Color(0.8, 0.6, 0.55), Vector2(1, 1), 0.0, 0.05, 0.9, 0.0, 0.3, 0.0],
	"bd_wall_d": [10, Color(0.85, 0.83, 0.91), Color(0.75, 0.72, 0.8), Vector2(1, 1), 0.0, 0.05, 0.9, 0.0, 0.3, 0.0],
	"bd_wall_e": [10, Color(0.96, 0.91, 0.76), Color(0.85, 0.8, 0.65), Vector2(1, 1), 0.0, 0.05, 0.9, 0.0, 0.3, 0.0],
	"bd_window": [0, Color(0.2, 0.27, 0.34), Color(0.2, 0.25, 0.3), Vector2(1, 1), 0.0, 0.1, 0.15, 0.3, 0.0, 0.0],
	"bd_hill": [5, Color(0.47, 0.57, 0.42), Color(0.36, 0.46, 0.34), Vector2(1, 1), 0.0, 0.05, 1.0, 0.0, 0.0, 0.0],
}

## foliage: [top, bottom, clump]
const FOLIAGE := {
	"leaves_a": [Color(0.52, 0.7, 0.25), Color(0.17, 0.34, 0.12), 2.2],
	"leaves_b": [Color(0.43, 0.62, 0.31), Color(0.14, 0.31, 0.17), 2.6],
	"leaves_c": [Color(0.7, 0.72, 0.27), Color(0.32, 0.4, 0.12), 2.2],
	"hedge": [Color(0.38, 0.57, 0.22), Color(0.13, 0.29, 0.1), 4.0],
}

## emissive: [colour, energy]
const EMIT := {
	"emit_panel": [Color(1.0, 0.97, 0.9), 2.2],
	"emit_lamp": [Color(1.0, 0.86, 0.62), 1.4],
	"emit_bulb": [Color(1.0, 0.8, 0.45), 4.0],
	"emit_button": [Color(1.0, 0.35, 0.22), 2.5],
	"emit_vend_warm": [Color(1.0, 0.76, 0.5), 1.5],
	"emit_vend_cool": [Color(0.62, 0.86, 1.0), 1.5],
	"emit_neon_pink": [Color(1.0, 0.3, 0.72), 3.2],
	"emit_menu": [Color(0.09, 0.1, 0.11), 0.6],
}

## animated screens: [tint, energy, animate, blocks]
const SCREENS := {
	"emit_screen": [Color(0.35, 0.85, 1.0), 1.5, 1.0, 10.0],
	"emit_tv": [Color(0.55, 0.72, 1.0), 1.3, 0.6, 6.0],
	"emit_marquee_pink": [Color(1.0, 0.35, 0.75), 1.8, 0.25, 3.0],
	"emit_marquee_cyan": [Color(0.3, 0.95, 1.0), 1.8, 0.25, 3.0],
	"emit_marquee_yellow": [Color(1.0, 0.85, 0.25), 1.8, 0.25, 3.0],
}

static var _cache := {}
static var _shaders := {}
static var unknown := {}


static func _shader(path: String) -> Shader:
	if not _shaders.has(path):
		_shaders[path] = load(path)
	return _shaders[path]


static func get_material(name: String) -> Material:
	var key := name.get_slice(".", 0)
	if _cache.has(key):
		return _cache[key]
	var m := _make(key)
	_cache[key] = m
	return m


static func _make(name: String) -> Material:
	if S.has(name):
		var e: Array = S[name]
		var m := ShaderMaterial.new()
		m.shader = _shader(SURFACE)
		m.set_shader_parameter("pattern", e[0])
		m.set_shader_parameter("color_a", e[1])
		m.set_shader_parameter("color_b", e[2])
		m.set_shader_parameter("cell", e[3])
		m.set_shader_parameter("joint", e[4])
		m.set_shader_parameter("variation", e[5])
		m.set_shader_parameter("roughness", e[6])
		m.set_shader_parameter("metallic", e[7])
		m.set_shader_parameter("bump", e[8])
		m.set_shader_parameter("grime", e[9])
		if name.begins_with("bd_"):
			m.set_shader_parameter("ao_amount", 0.0)
			m.set_shader_parameter("macro", 0.04)
		if name in ["paving_plaza"]:
			m.set_shader_parameter("radial_center", Vector2(0.0, -2.5))
		return m
	if FOLIAGE.has(name):
		var f: Array = FOLIAGE[name]
		var fm := ShaderMaterial.new()
		fm.shader = _shader("res://shaders/arena_foliage.gdshader")
		fm.set_shader_parameter("color_top", f[0])
		fm.set_shader_parameter("color_bottom", f[1])
		fm.set_shader_parameter("clump", f[2])
		fm.set_shader_parameter("wind", 0.0 if name == "hedge" else 0.05)
		return fm
	if EMIT.has(name):
		var em: Array = EMIT[name]
		var s := StandardMaterial3D.new()
		s.albedo_color = em[0]
		s.emission_enabled = true
		s.emission = em[0]
		s.emission_energy_multiplier = em[1]
		s.roughness = 0.4
		return s
	if SCREENS.has(name):
		var sc: Array = SCREENS[name]
		var sm := ShaderMaterial.new()
		sm.shader = _shader("res://shaders/arena_screen.gdshader")
		sm.set_shader_parameter("tint", sc[0])
		sm.set_shader_parameter("energy", sc[1])
		sm.set_shader_parameter("animate", sc[2])
		sm.set_shader_parameter("blocks", sc[3])
		return sm
	match name:
		"palm_leaf":
			var lm := ShaderMaterial.new()
			lm.shader = _shader("res://shaders/arena_leaf.gdshader")
			return lm
		"chainlink", "net":
			var mm := ShaderMaterial.new()
			mm.shader = _shader("res://shaders/arena_mesh.gdshader")
			if name == "net":
				mm.set_shader_parameter("kind", 1)
				mm.set_shader_parameter("color", Color(0.95, 0.95, 0.93))
				mm.set_shader_parameter("cell", 0.07)
				mm.set_shader_parameter("wire", 0.008)
				mm.set_shader_parameter("metallic", 0.0)
				mm.set_shader_parameter("roughness", 0.9)
			return mm
		"water", "water_fall":
			var wm := ShaderMaterial.new()
			wm.shader = _shader("res://shaders/arena_water.gdshader")
			wm.set_shader_parameter("flow", 1.0 if name == "water_fall" else 0.0)
			wm.set_shader_parameter("alpha", 0.7 if name == "water_fall" else 0.82)
			return wm
		"glass", "polycarb", "water_jug":
			var g := StandardMaterial3D.new()
			g.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			g.cull_mode = BaseMaterial3D.CULL_DISABLED
			g.roughness = 0.05 if name == "glass" else 0.25
			g.metallic = 0.25
			g.metallic_specular = 0.8
			g.albedo_color = {"glass": Color(0.62, 0.78, 0.82, 0.22), "polycarb": Color(0.85, 0.9, 0.95, 0.35), "water_jug": Color(0.45, 0.7, 0.95, 0.5)}[name]
			return g
		"col":
			var c := StandardMaterial3D.new()
			c.albedo_color = Color(1, 0, 1)
			return c
	unknown[name] = true
	var u := StandardMaterial3D.new()
	u.albedo_color = Color(1, 0, 1)
	push_warning("ArenaMaterials: unknown material " + name)
	return u


## Replace imported placeholder materials on every MeshInstance under root.
static func apply_to(root: Node) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = mi.mesh
		if mesh == null:
			continue
		for i in mesh.get_surface_count():
			var src := mesh.surface_get_material(i)
			if src == null:
				continue
			mi.set_surface_override_material(i, get_material(src.resource_name))
