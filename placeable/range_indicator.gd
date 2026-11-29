class_name RangeIndicator
extends MeshInstance3D

## Disco rosso a terra che mostra l'area d'effetto di un'unità (nodo AreaInfluence).
## Se l'unità ha `cone_angle_degrees` (es. Strillone) diventa uno spicchio che ruota con lei.
## Si crea con RangeIndicator.attach_to(unità) e si mostra/nasconde con set_shown().

const SHADER := preload("res://placeable/range_indicator.gdshader")
const FADE_TIME := 0.15
## Altezza sopra il terreno, per non sfarfallare con il pavimento.
const GROUND_OFFSET := 0.04

var _material: ShaderMaterial
var _tween: Tween
var _shown := false
var _unit: Node3D
var _is_sector := false


## Crea l'indicatore per un'unità che ha un'area d'effetto. Restituisce null se non ce l'ha.
static func attach_to(unit: Node3D) -> RangeIndicator:
	var radius := get_influence_radius(unit)
	if radius <= 0.0:
		return null
	var indicator := RangeIndicator.new()
	indicator.name = "RangeIndicator"
	indicator._build(radius)
	indicator._unit = unit
	var cone: Variant = unit.get("cone_angle_degrees")
	if cone != null and float(cone) < 360.0:
		indicator._is_sector = true
		indicator._material.set_shader_parameter("sector_angle", deg_to_rad(float(cone)))
	unit.add_child(indicator)
	indicator._follow(unit)
	return indicator


## Raggio dell'area d'effetto in metri (0 se l'unità non ne ha una).
static func get_influence_radius(unit: Node3D) -> float:
	var area := unit.find_child("AreaInfluence", true, false) as Area3D
	if area == null:
		return 0.0
	for child in area.get_children():
		var collision := child as CollisionShape3D
		if collision == null or collision.shape == null:
			continue
		var scale_xz := collision.global_basis.get_scale().x
		if collision.shape is CylinderShape3D:
			return (collision.shape as CylinderShape3D).radius * scale_xz
		if collision.shape is SphereShape3D:
			return (collision.shape as SphereShape3D).radius * scale_xz
	return 0.0


func set_shown(shown: bool) -> void:
	if shown == _shown:
		return
	_shown = shown
	if _tween:
		_tween.kill()
	if shown:
		visible = true
	_tween = create_tween()
	_tween.tween_property(_material, "shader_parameter/intensity", 1.0 if shown else 0.0, FADE_TIME)
	if not shown:
		_tween.tween_callback(hide)


## Aggiorna l'ampiezza dello spicchio (es. dopo un upgrade che allarga il cono).
func set_sector_degrees(degrees: float) -> void:
	_is_sector = degrees < 360.0
	_material.set_shader_parameter("sector_angle", deg_to_rad(degrees) if _is_sector else TAU)
	if is_instance_valid(_unit):
		_follow(_unit)


func is_shown() -> bool:
	return _shown


func _build(radius: float) -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(radius * 2.0, radius * 2.0)
	mesh = plane
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.set_shader_parameter("intensity", 0.0)
	material_override = _material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Indipendente da rotazione e altezza dell'unità: resta piatto a terra.
	top_level = true
	visible = false


func _follow(unit: Node3D) -> void:
	var yaw := 0.0
	if _is_sector and unit.has_method("get_facing"):
		var facing: Vector3 = unit.get_facing()
		yaw = atan2(-facing.x, -facing.z)
	global_transform = Transform3D(Basis(Vector3.UP, yaw), Vector3(unit.global_position.x, GROUND_OFFSET, unit.global_position.z))


# Lo spicchio segue la direzione in cui guarda l'unità (solo quando è visibile).
func _process(_delta: float) -> void:
	if _is_sector and visible and is_instance_valid(_unit):
		_follow(_unit)
