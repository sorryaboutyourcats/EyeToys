class_name CalibFit
extends RefCounted
## Fits the gaze correction: target = A * [raw_yaw, raw_pitch, 1] for each
## axis (an affine map in head-local degrees: fixes offsets, scale errors such as
## "looking up reads too high", and small rotations). Ridge-regularised toward
## the identity so a few noisy points can't produce a wild correction.

const RIDGE := 50.0


## points: Array of {raw: Vector2, target: Vector2} (degrees).
## Returns {ok, coeffs: PackedFloat32Array(6), before: float, after: float, kind: String}.
static func fit(points: Array) -> Dictionary:
	if points.size() < 3:
		return {"ok": false, "message": "not enough points"}
	var before := mean_error(points, PackedFloat32Array())
	var coeffs: PackedFloat32Array
	var kind := "affine"
	if points.size() >= 6:
		var cy := _solve_axis(points, 0, Vector3(1, 0, 0))
		var cp := _solve_axis(points, 1, Vector3(0, 1, 0))
		coeffs = PackedFloat32Array([cy.x, cy.y, cy.z, cp.x, cp.y, cp.z])
		# Sanity: gains far from 1 mean bad data; fall back to an offset.
		if coeffs[0] < 0.6 or coeffs[0] > 1.6 or coeffs[4] < 0.6 or coeffs[4] > 1.6 or absf(coeffs[1]) > 0.4 or absf(coeffs[3]) > 0.4:
			coeffs = PackedFloat32Array()
	if coeffs.is_empty():
		kind = "offset"
		var off := Vector2.ZERO
		for p in points:
			off += p.target - p.raw
		off /= points.size()
		coeffs = PackedFloat32Array([1, 0, off.x, 0, 1, off.y])
	var after := mean_error(points, coeffs)
	return {"ok": true, "coeffs": coeffs, "before": before, "after": after, "kind": kind}


static func mean_error(points: Array, coeffs: PackedFloat32Array) -> float:
	var s := 0.0
	for p in points:
		s += (Gaze.correct_angles(p.raw, coeffs) - p.target).length()
	return s / maxf(points.size(), 1)


# Least squares with ridge toward `identity` for one output axis (0 = yaw, 1 = pitch).
static func _solve_axis(points: Array, axis: int, identity: Vector3) -> Vector3:
	var xtx := [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
	var xty := [0.0, 0.0, 0.0]
	for p in points:
		var x := [p.raw.x, p.raw.y, 1.0]
		var t: float = p.target.x if axis == 0 else p.target.y
		for i in 3:
			xty[i] += x[i] * t
			for j in 3:
				xtx[i][j] += x[i] * x[j]
	# Ridge on the gains only (not the offset), pulling toward the identity map.
	for i in 2:
		xtx[i][i] += RIDGE
		xty[i] += RIDGE * identity[i]
	var m := Basis(Vector3(xtx[0][0], xtx[1][0], xtx[2][0]), Vector3(xtx[0][1], xtx[1][1], xtx[2][1]), Vector3(xtx[0][2], xtx[1][2], xtx[2][2]))
	if absf(m.determinant()) < 1e-6:
		return identity
	return m.inverse() * Vector3(xty[0], xty[1], xty[2])


static func median(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var v := values.duplicate()
	v.sort()
	var n := v.size()
	return v[n / 2] if n % 2 == 1 else (v[n / 2 - 1] + v[n / 2]) * 0.5
