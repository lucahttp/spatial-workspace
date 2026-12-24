class_name PicoUiTokens extends RefCounted
## PICO Design Tokens for Spatial Workspace
## Pure constants + helpers; no Godot scene-tree dependencies.
## Derived from PICO OS 6 Spatial Design Guidelines (developer.picoxr.com, consulted 2026-12-22).
##
## Usage:
##   PicoUiTokens.clamp_font_px(11)        -> 12
##   PicoUiTokens.pico_font_px("body_m")   -> 14
##   PicoUiTokens.line_height_for_lines(3, 16) -> 28 (1.75x)

# --- FOV safe zones (degrees) ------------------------------------------------
const FOV_SAFE_H_DEG: float = 33.5          # Primary content horizontal
const FOV_SAFE_V_DEG: float = 20.0          # Primary content vertical
const FOV_MAX_H_DEG: float = 42.0           # Absolute max horizontal
const FOV_MAX_V_DEG: float = 22.5           # Absolute max vertical

# --- Planar window defaults (dp) --------------------------------------------
const PLANAR_DEFAULT_W_DP: int = 1280
const PLANAR_DEFAULT_H_DP: int = 720
const PLANAR_DEPTH_DP: int = 640
const PLANAR_MIN_W_DP: int = 320
const PLANAR_MIN_H_DP: int = 180
const PLANAR_MAX_W_DP: int = 2700
const PLANAR_MAX_H_DP: int = 1800
const PLANAR_INITIAL_DISTANCE_M: float = 1.75

# --- Volumetric window defaults (dp) ----------------------------------------
const VOLUMETRIC_DEFAULT_DP: int = 960
const VOLUMETRIC_MIN_DP: int = 320
const VOLUMETRIC_MAX_DP: int = 2700

# --- Typography scale (sp / dp equivalent) -----------------------------------
# Display
const FONT_DISPLAY_L_PX: int = 40
const FONT_DISPLAY_M_PX: int = 32
const FONT_DISPLAY_S_PX: int = 28
# Headline
const FONT_HEADLINE_L_PX: int = 24
const FONT_HEADLINE_M_PX: int = 20
const FONT_HEADLINE_S_PX: int = 16
# Title
const FONT_TITLE_L_PX: int = 20
const FONT_TITLE_M_PX: int = 16
const FONT_TITLE_S_PX: int = 14
# Label
const FONT_LABEL_L_PX: int = 14
const FONT_LABEL_M_PX: int = 12
# Body
const FONT_BODY_L_PX: int = 16
const FONT_BODY_M_PX: int = 14
const FONT_BODY_S_PX: int = 12

# Min floor for any legible/interactive text
const MIN_FONT_PX: int = 12

# Line heights (ratios)
const LINE_HEIGHT_RATIO_SINGLE: float = 1.25   # 1–2 lines
const LINE_HEIGHT_RATIO_MULTI_MIN: float = 1.5  # 3+ lines minimum
const LINE_HEIGHT_RATIO_MULTI_MAX: float = 1.75 # 3+ lines maximum (reading)

# --- Hotspot / touch target ---------------------------------------------------
const HOTSPOT_DP: int = 56
const HOTSPOT_SWITCH_W_DP: int = 40
const HOTSPOT_SWITCH_H_DP: int = 36

# --- Motion durations (ms) ----------------------------------------------------
const MOTION_FEEDBACK_MS: int = 300       # Small feedback/reminder < 300 ms
const MOTION_TRANSITION_MIN_MS: int = 300 # Large/framework transitions 300–800 ms
const MOTION_TRANSITION_MAX_MS: int = 800
const MOTION_REDUCED_MS: int = 120        # When reduced_motion is active

# --- Component geometry (dp) --------------------------------------------------
const TOOLBAR_ELEVATION_DP: int = 16
const AUGMENT_MARGIN_DP: int = 32
const AUGMENT_FORWARD_DP: int = 16
const SNACK_BOTTOM_MARGIN_DP: int = 32
const SNACK_FORWARD_DP: int = 32
const SNACK_MAX_WIDTH_DP: int = 480
const SNACK_AUTO_DISMISS_MS: int = 4000
const SHEET_ELEVATION_DP: int = 32
const DIALOG_ALERT_ELEVATION_DP: int = 64

# --- Audio --------------------------------------------------------------------
const DEFAULT_VOLUME: float = 0.5

# --- Helpers ------------------------------------------------------------------

## Clamp a font pixel size to the PICO minimum (12 px).
static func clamp_font_px(px: int, min_px: int = MIN_FONT_PX) -> int:
	return maxi(px, min_px)

## Compute line height in pixels for a given line count and font size.
## 1–2 lines: 125% ; 3+ lines: 150–175% (defaults to 175% for reading).
static func line_height_for_lines(lines: int, font_px: int, reading: bool = true) -> int:
	var ratio: float = LINE_HEIGHT_RATIO_SINGLE
	if lines >= 3:
		ratio = LINE_HEIGHT_RATIO_MULTI_MAX if reading else LINE_HEIGHT_RATIO_MULTI_MIN
	return roundi(font_px * ratio)

## Check if a pixel size meets the 56×56 dp hotspot requirement.
static func hotspot_ok(px: int) -> bool:
	return px >= HOTSPOT_DP

## Angular size in degrees for an object of size_m at distance_m.
static func angular_size_deg(size_m: float, distance_m: float) -> float:
	if distance_m <= 0.0:
		return 0.0
	return rad_to_deg(2.0 * atan(size_m / (2.0 * distance_m)))

## Get motion duration in milliseconds for a kind.
## kind: "feedback" | "transition" | "reduced"
static func motion_ms(kind: String) -> int:
	match kind:
		"feedback": return MOTION_FEEDBACK_MS
		"transition": return MOTION_TRANSITION_MAX_MS
		"reduced": return MOTION_REDUCED_MS
		_: return MOTION_FEEDBACK_MS

## PICO typography token by name.
## token: "display_l" | "display_m" | "display_s" |
##        "headline_l" | "headline_m" | "headline_s" |
##        "title_l" | "title_m" | "title_s" |
##        "label_l" | "label_m" |
##        "body_l" | "body_m" | "body_s"
static func pico_font_px(token: String) -> int:
	match token.to_lower():
		"display_l": return FONT_DISPLAY_L_PX
		"display_m": return FONT_DISPLAY_M_PX
		"display_s": return FONT_DISPLAY_S_PX
		"headline_l": return FONT_HEADLINE_L_PX
		"headline_m": return FONT_HEADLINE_M_PX
		"headline_s": return FONT_HEADLINE_S_PX
		"title_l": return FONT_TITLE_L_PX
		"title_m": return FONT_TITLE_M_PX
		"title_s": return FONT_TITLE_S_PX
		"label_l": return FONT_LABEL_L_PX
		"label_m": return FONT_LABEL_M_PX
		"body_l": return FONT_BODY_L_PX
		"body_m": return FONT_BODY_M_PX
		"body_s": return FONT_BODY_S_PX
		_: return MIN_FONT_PX