extends RefCounted
## Plattformsanpassning: samma spel på dator och i mobilens webbläsare.
## - Compatibility-grafiken (webb/OpenGL) blir ljusare än Forward+, så exponeringen sänks.
## - På mobil stängs dyra effekter av och gräset glesas ut, så att det flyter på en telefon.
## Testa mobilläget på datorn med:  godot --path . -- --mobile


static var _mobile := -1


static func is_mobile() -> bool:
	if _mobile < 0:
		_mobile = 1 if _detect_mobile() else 0
	return _mobile == 1


static func _detect_mobile() -> bool:
	if OS.get_cmdline_user_args().has("--mobile"):
		return true
	# Webben: ?mobile i adressen ger mobilläget även i en datorwebbläsare (för att testa).
	if OS.has_feature("web") and bool(JavaScriptBridge.eval("location.search.indexOf('mobile') >= 0", true)):
		return true
	return OS.has_feature("mobile") or OS.has_feature("web_android") or OS.has_feature("web_ios")


static func is_compat() -> bool:
	return RenderingServer.get_current_rendering_method() == "gl_compatibility"


## Andel av gräset som planteras (1 = allt).
static func grass_density() -> float:
	return 0.28 if is_mobile() else 1.0


static func apply(scene: Node) -> void:
	var win := scene.get_tree().root
	if not win.size_changed.is_connected(_fit_ui.bind(win)):
		win.size_changed.connect(_fit_ui.bind(win))
	_fit_ui(win)
	var we := scene.find_children("*", "WorldEnvironment", true, false)
	var env: Environment = we[0].environment if not we.is_empty() else null
	if env and is_compat():
		env.tonemap_exposure = 0.5          # (sätts absolut: miljön delas mellan omstarter)
	if not is_mobile():
		return
	var vp := scene.get_viewport()
	vp.msaa_3d = Viewport.MSAA_DISABLED
	RenderingServer.directional_shadow_atlas_set_size(2048, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	for sun in scene.find_children("*", "DirectionalLight3D", true, false):
		(sun as DirectionalLight3D).directional_shadow_max_distance = minf((sun as DirectionalLight3D).directional_shadow_max_distance, 60.0)
	if env:
		env.ssao_enabled = false
		env.ssil_enabled = false
		# Glöden suddar hela bilden i flera steg varje bildruta: dyrt på mobil, syns knappt.
		env.glow_enabled = false


static var _quality := 1.0


## Mobil: 3D-upplösningen gånger q (perf_governor.gd sänker den om telefonen inte hinner).
static func set_quality(win: Window, q: float) -> void:
	_quality = q
	_fit_ui(win)


## Gränssnittet är ritat för 1280×720. På en stående skärm skalas det efter bredden
## i stället (som 720×1280), annars blir knappar och text pyttesmå.
static func _fit_ui(win: Window) -> void:
	var sz := win.size
	if is_mobile():
		# Rendera 3D med högst ~0,7 megapixel (en iPhone har ~3 MP); UI:t förblir skarpt.
		win.scaling_3d_scale = clampf(sqrt(700000.0 / maxf(float(sz.x * sz.y), 1.0)), 0.4, 0.8) * _quality
	if sz.y > sz.x:
		win.content_scale_size = Vector2i(720, 1280)
	else:
		win.content_scale_size = Vector2i(1280, 720)
