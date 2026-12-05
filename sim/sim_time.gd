class_name SimTime
## Station time. One tick is ten minutes; the station keeps a 24-hour day.

const TICK_MINUTES := 10
const TICKS_PER_HOUR := 6
const TICKS_PER_DAY := 144


static func day(tick: int) -> int:
	@warning_ignore("integer_division")
	return tick / TICKS_PER_DAY


static func hour(tick: int) -> float:
	return float(tick % TICKS_PER_DAY) / TICKS_PER_HOUR


static func clock(tick: int) -> String:
	var t := tick % TICKS_PER_DAY
	@warning_ignore("integer_division")
	return "%02d:%02d" % [t / TICKS_PER_HOUR, (t % TICKS_PER_HOUR) * TICK_MINUTES]


static func stamp(tick: int) -> String:
	return "Day %d %s" % [day(tick) + 1, clock(tick)]


## True if `h` falls inside the window that opens at `from` and runs to `to`,
## wrapping past midnight. A window with from == to never closes.
static func in_window(h: float, from: float, to: float) -> bool:
	if is_equal_approx(from, to):
		return true
	if from < to:
		return h >= from and h < to
	return h >= from or h < to
