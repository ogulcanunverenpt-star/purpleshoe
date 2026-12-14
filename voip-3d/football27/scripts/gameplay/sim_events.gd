class_name SimEvents
extends RefCounted
## Gameplay event bus owned by a SimContext. Core systems emit, presentation
## (HUD, audio, drills, commentary later) listens.

signal kicked(player: Node3D, kind: int, power: float)
signal possession_changed(new_holder: Node3D, old_holder: Node3D)
signal ball_contact(flags: int, speed: float)
signal keeper_save(keeper: Node3D, caught: bool)
signal tackle(tackler: Node3D, victim: Node3D, success: bool)
signal first_touch(player: Node3D, quality: float)
## Illegal challenge. severity: 0 careless, 1 reckless (caution), 2 excessive force (send-off).
signal foul(offender: Node3D, victim: Node3D, severity: int)
signal header(player: Node3D)
signal slide_tackle(player: Node3D, won_ball: bool)
signal body_deflection(player: Node3D)
