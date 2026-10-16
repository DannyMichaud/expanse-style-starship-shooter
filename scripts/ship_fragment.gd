class_name ShipFragment
extends Node3D
## A piece torn off a ship (Ship.break_away): its hull sections and the guns,
## scars and vents that were on them, tumbling away as wreckage. Visual only.
## The node sits at the piece's centre so it tumbles about that; `body`
## holds the piece in the ship space it came from.

var velocity := Vector3.ZERO
var ang_vel := Vector3.ZERO
var body := Node3D.new()


func _init() -> void:
	add_child(body)


func step(dt: float) -> void:
	position += velocity * dt
	if ang_vel.length_squared() > 1e-12:
		basis = (Basis(ang_vel.normalized(), ang_vel.length() * dt) * basis).orthonormalized()
