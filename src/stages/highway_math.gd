class_name HighwayMath
extends RefCounted

const WORLD_WIDTH: float = 1024.0
const HALF_WORLD_WIDTH: float = 512.0


static func wrap_x(wx: float) -> float:
	return fposmod(wx, WORLD_WIDTH)


static func rel_x(wx: float, ref_x: float) -> float:
	return wrapf(wx - ref_x, -HALF_WORLD_WIDTH, HALF_WORLD_WIDTH)


static func wrap_near(wx: float, cam_x: float) -> float:
	return cam_x + wrapf(wx - cam_x, -HALF_WORLD_WIDTH, HALF_WORLD_WIDTH)


static func wrapped_dx(a: float, b: float) -> float:
	return absf(wrapf(a - b, -HALF_WORLD_WIDTH, HALF_WORLD_WIDTH))
