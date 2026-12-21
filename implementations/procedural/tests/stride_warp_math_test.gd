extends SceneTree
## Height warping must preserve contact, monotonicity and smooth band joins.

func _initialize() -> void:
	var failures: Array[String] = []
	var smallest_step := INF
	var maximum_join_acceleration := 0.0
	for spatial: float in [.08,.35,.44,.77,1.0]:
		for swing: float in [0.0,.5,1.0]:
			var previous := 0.0
			for i in range(1001):
				var height := float(i)*.0003
				var warped := LocomotionStrideWarp.warp_swing_height(height,spatial,swing)
				if not is_finite(warped) or warped < 0 or warped > height+.00000001:
					failures.append("Invalid warped height")
				if height <= .006 and warped != height:
					failures.append("Contact-band height changed")
				if i > 0:
					smallest_step = minf(smallest_step,warped-previous)
					if warped <= previous:
						failures.append("Height mapping introduced a pause or reversal")
				previous = warped
			for join: float in [.006,.020]:
				var h := .000001
				var a := LocomotionStrideWarp.warp_swing_height(join-h,spatial,swing)
				var b := LocomotionStrideWarp.warp_swing_height(join,spatial,swing)
				var c := LocomotionStrideWarp.warp_swing_height(join+h,spatial,swing)
				var acceleration := absf(c-2*b+a)/(h*h)
				maximum_join_acceleration = maxf(maximum_join_acceleration,acceleration)
				if acceleration > .001:
					failures.append("Height mapping lost C2 at a band join")
	var report := {"status":"pass" if failures.is_empty() else "fail","failures":failures,"samples":15015,
		"minimum_positive_height_step_m":smallest_step,"maximum_band_join_second_difference":maximum_join_acceleration,
		"scope":"height monotonicity, contact preservation and C2 joins; not motion quality"}
	FileAccess.open("res://reports/stride_warp_math.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t"))
	print("STRIDE_WARP_MATH ",report)
	quit(0 if failures.is_empty() else 1)
