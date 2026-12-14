class_name TestBase
extends RefCounted
## Minimal assertion helpers for the headless test runner.
## Each test must finish with done(); if a runtime error aborts it, the runner
## sees completed == false and reports a failure.

var current_failures := 0
var checks := 0
var completed := false


func check(cond: bool, msg: String) -> void:
	checks += 1
	if not cond:
		current_failures += 1
		print("        assert failed: %s" % msg)


func near(a: float, b: float, tol: float, msg: String) -> void:
	check(absf(a - b) <= tol, "%s (got %.4f, expected %.4f ± %.4f)" % [msg, a, b, tol])


func between(v: float, lo: float, hi: float, msg: String) -> void:
	check(v >= lo and v <= hi, "%s (got %.4f, expected [%.4f, %.4f])" % [msg, v, lo, hi])


func done() -> void:
	completed = true


static func simulate(s: BallState, seconds: float, dt: float = 1.0 / 360.0, world: BallWorld = null) -> int:
	var flags := 0
	for i in int(seconds / dt):
		flags |= BallPhysics.step(s, dt, world)
	return flags
