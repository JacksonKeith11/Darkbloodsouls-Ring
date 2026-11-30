class_name UiStyle
extends RefCounted
## Shared look for the HUD (hud.gd) and the menus (menus.gd).

static var _serif: SystemFont


## The title face: a carved-looking serif if the system has one.
static func serif() -> SystemFont:
	if _serif == null:
		_serif = SystemFont.new()
		_serif.font_names = PackedStringArray(["Cinzel", "Trajan Pro", "Georgia", "Times New Roman", "serif"])
	return _serif
