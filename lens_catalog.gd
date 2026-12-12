extends RefCounted

const DEFAULT := "ef35_14"
const STANDARD_ZOOM := "ef24_85"

# Focal length and apertures are listed in wide/tele order. Focus distances are in meters.
# Specs from the Canon EF overview at cnphotos.net.
const MODELS := {
	"ef14_28": {"name": "EF 14mm f/2.8L USM", "focal": Vector2i(14, 14), "open": Vector2(2.8, 2.8), "closed": Vector2(22, 22), "focus": 0.25},
	"ef24_14": {"name": "EF 24mm f/1.4L USM", "focal": Vector2i(24, 24), "open": Vector2(1.4, 1.4), "closed": Vector2(22, 22), "focus": 0.25},
	"ef35_14": {"name": "EF 35mm f/1.4L USM", "focal": Vector2i(35, 35), "open": Vector2(1.4, 1.4), "closed": Vector2(22, 22), "focus": 0.30},
	"ef50_14": {"name": "EF 50mm f/1.4 USM", "focal": Vector2i(50, 50), "open": Vector2(1.4, 1.4), "closed": Vector2(22, 22), "focus": 0.45},
	"ef50_18_ii": {"name": "EF 50mm f/1.8 II", "focal": Vector2i(50, 50), "open": Vector2(1.8, 1.8), "closed": Vector2(22, 22), "focus": 0.45},
	"ef85_12": {"name": "EF 85mm f/1.2L USM", "focal": Vector2i(85, 85), "open": Vector2(1.2, 1.2), "closed": Vector2(16, 16), "focus": 0.95},
	"ef85_18": {"name": "EF 85mm f/1.8 USM", "focal": Vector2i(85, 85), "open": Vector2(1.8, 1.8), "closed": Vector2(22, 22), "focus": 0.85},
	"ef100_28_macro": {"name": "EF 100mm f/2.8 Macro USM", "focal": Vector2i(100, 100), "open": Vector2(2.8, 2.8), "closed": Vector2(32, 32), "focus": 0.31},
	"ef135_2": {"name": "EF 135mm f/2L USM", "focal": Vector2i(135, 135), "open": Vector2(2, 2), "closed": Vector2(32, 32), "focus": 0.90},
	"ef300_4_is": {"name": "EF 300mm f/4L IS USM", "focal": Vector2i(300, 300), "open": Vector2(4, 4), "closed": Vector2(32, 32), "focus": 1.50},
	"ef17_35": {"name": "EF 17–35mm f/2.8L USM", "focal": Vector2i(17, 35), "open": Vector2(2.8, 2.8), "closed": Vector2(22, 22), "focus": 0.42},
	"ef24_85": {"name": "EF 24–85mm f/3.5–4.5 USM", "focal": Vector2i(24, 85), "open": Vector2(3.5, 4.5), "closed": Vector2(22, 32), "focus": 0.50},
	"ef28_70": {"name": "EF 28–70mm f/2.8L USM", "focal": Vector2i(28, 70), "open": Vector2(2.8, 2.8), "closed": Vector2(22, 22), "focus": 0.50},
	"ef70_200": {"name": "EF 70–200mm f/2.8L USM", "focal": Vector2i(70, 200), "open": Vector2(2.8, 2.8), "closed": Vector2(32, 32), "focus": 1.50},
	"ef100_400": {"name": "EF 100–400mm f/4.5–5.6L IS USM", "focal": Vector2i(100, 400), "open": Vector2(4.5, 5.6), "closed": Vector2(32, 38), "focus": 1.80}
}
