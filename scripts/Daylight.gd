class_name Daylight
extends RefCounted

## The lighting setup every level shares.
##
## Built in code rather than authored as a .tres for the same reason the
## AnimationTree is: a resource file is an opaque block of properties that
## cannot be reviewed or tested, and these values are the difference between a
## world you can read and one you cannot.
##
## The brief is "he can tell where he is meant to go without being told", so
## every choice here serves depth and separation rather than realism:
##
## - Sky-sourced ambient, so a face turned away from the sun is still coloured
##	 and legible instead of flat black. The old flat grey sky lit nothing.
## - SSAO, which is what actually makes a box look like it is SITTING on the
##	 floor rather than hovering over it. The single biggest readability win.
## - Distance fog, so far geometry recedes and near geometry reads as near.
## - A sun off to one side, so vertical faces and horizontal tops catch
##	 different amounts of light and edges separate without any outline.

## Depth cue only. The first value greyed the far edge of a 40m level into a
## wall of haze, which read as the world running out rather than receding.
const FOG_DENSITY := 0.0028
const SHADOW_DISTANCE := 70.0


static func sky() -> Sky:
	var mat := ProceduralSkyMaterial.new()
	# Deep overhead fading to a pale warm horizon: reads as a bright day and,
	# more usefully, tells you which way is up from any camera angle.
	mat.sky_top_color = Color(0.25, 0.50, 0.88)
	mat.sky_horizon_color = Color(0.80, 0.88, 0.96)
	mat.sky_curve = 0.15
	mat.ground_horizon_color = Color(0.80, 0.88, 0.96)
	# Soft haze, not dirt. The play area is a floating plane, so the lower half
	# of the sky is in shot constantly; a brown band sat across the horizon at
	# eye level and made the whole world look grubby.
	mat.ground_bottom_color = Color(0.58, 0.64, 0.70)
	mat.sun_angle_max = 12.0
	mat.sun_curve = 0.08

	var s := Sky.new()
	s.sky_material = mat
	return s


static func environment() -> Environment:
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	e.sky = sky()

	# Shadowed faces take their fill light from the sky, so they come back as
	# blue-grey rather than black. Nothing in a platformer should be unreadable
	# just because it is facing away from the sun.
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_sky_contribution = 1.0
	e.ambient_light_energy = 1.0

	# Contact shadows in the crease where two surfaces meet. This is what makes
	# a platform look like it is resting on the ground instead of floating, and
	# it costs nothing in art.
	e.ssao_enabled = true
	e.ssao_radius = 0.6
	e.ssao_intensity = 2.2
	e.ssao_power = 1.5

	# Depth cue: distant geometry washes toward the sky colour, so a far ledge
	# reads as far rather than small.
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	e.fog_light_color = Color(0.78, 0.86, 0.95)
	e.fog_density = FOG_DENSITY
	e.fog_sky_affect = 0.0		# the sky is already the right colour

	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_white = 6.0
	# A touch of extra saturation. The audience is six.
	e.adjustment_enabled = true
	e.adjustment_saturation = 1.12
	return e


## Points and tunes the sun. Kept separate from the environment because it is a
## node in the level, not a resource.
static func apply_sun(sun: DirectionalLight3D) -> void:
	# High and off to one side. Straight down would light every surface evenly
	# and flatten the whole level; low would throw shadows long enough to hide
	# the platform you are aiming at.
	sun.rotation = Vector3(deg_to_rad(-52.0), deg_to_rad(-40.0), 0.0)
	sun.light_color = Color(1.0, 0.97, 0.90)
	sun.light_energy = 1.35

	sun.shadow_enabled = true
	# A soft edge, so a shadow reads as a shadow and not as painted geometry.
	sun.light_angular_distance = 1.4
	sun.shadow_blur = 1.2
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_max_distance = SHADOW_DISTANCE
	# Peter-panning versus acne: normal_bias carries most of it, so bias can
	# stay small and keep contact shadows attached to their feet.
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.0
