class_name DialogueView
extends Control
## Caixa de fala de novel: retângulo escuro meio transparente embaixo da tela,
## plaquinha com o nome de quem fala e os retratos dos personagens por trás.
## Usada pelo jogo (StoryPlayer) e pelo editor de história.
##
## Uma fala é um dicionário:
##   {"speaker": "<id do personagem>" ou "" (narrador), "text": "...",
##    "portraits": [{"character", "expression", "x", "y", "scale", "flip"}]}
## x, y = ponto de baixo, no meio do retrato, na tela de referência 1280x720
## (presa embaixo e centralizada quando a janela é mais larga).

signal advance_requested()
signal skip_requested()

const REF_SIZE := Vector2(1280, 720)
const BOX_WIDTH := 1140.0
const BOX_HEIGHT := 172.0
const BOX_BOTTOM_GAP := 18.0
const BOX_BG := Color(0.04, 0.05, 0.07, 0.72)
const DIM := Color(0, 0, 0, 0.28)
const CHARS_PER_SECOND := 42.0
const SILHOUETTE_SIZE := Vector2(400, 560)
const NARRATOR_TEXT := HudSkin.CREAM_DARK
const OTHER_TINT := Color(0.45, 0.46, 0.52)   # quem não está falando fica mais escuro
const DEFAULT_NAME_COLOR := HudSkin.BRASS

var speaker_id: String = ""
var portraits: Array = []
var characters: Dictionary = {}

var _dim: ColorRect
var _portraits_layer: Control
var _box: Panel
var _text: Label
var _name_plate: PanelContainer
var _name_label: Label
var _arrow: Control
var _skip: Button
var _revealing := false
var _shown := 0.0
var _time := 0.0
var _font: Font


func _ready() -> void:
	_font = ThemeDB.fallback_font
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP   # com a fala aberta o clique não vai para a HUD
	_build()
	resized.connect(_layout)
	_layout()
	set_process(is_visible_in_tree())


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_node_ready():
		set_process(is_visible_in_tree())


## Mostra uma fala. instant = texto inteiro de uma vez (editor).
func show_line(line: Dictionary, chars: Dictionary, instant: bool = false) -> void:
	characters = chars
	speaker_id = str(line.get("speaker", ""))
	portraits = (line.get("portraits", []) as Array).duplicate(true)
	var has_speaker := speaker_id != "" and characters.has(speaker_id)
	_name_plate.visible = has_speaker
	if has_speaker:
		var c: Dictionary = characters[speaker_id]
		var col := StoryAssets.parse_color(c.get("color", ""), DEFAULT_NAME_COLOR)
		_name_label.text = str(c.get("name", speaker_id))
		_name_label.add_theme_color_override("font_color", col.lightened(0.25))
		var sb := HudSkin.box(Color(col.darkened(0.6), 0.95), col, 2, 8, 6.0)
		sb.content_margin_left = 16
		sb.content_margin_right = 16
		_name_plate.add_theme_stylebox_override("panel", sb)
		_name_plate.reset_size()
	_text.add_theme_color_override("font_color", HudSkin.CREAM if has_speaker else NARRATOR_TEXT)
	_text.text = str(line.get("text", ""))
	if instant:
		complete()
	else:
		_shown = 0.0
		_revealing = true
		_text.visible_characters = 0
	_portraits_layer.queue_redraw()


## O texto ainda está aparecendo letra por letra?
func is_revealing() -> bool:
	return _revealing


## Mostra o resto da frase de uma vez.
func complete() -> void:
	_revealing = false
	_text.visible_characters = -1


## Deslocamento da tela de referência 1280x720 para a tela atual.
func ref_offset() -> Vector2:
	return Vector2((size.x - REF_SIZE.x) / 2.0, size.y - REF_SIZE.y)


## Retângulo do retrato i na tela.
func portrait_rect(i: int) -> Rect2:
	var p: Dictionary = portraits[i]
	var tex := StoryAssets.portrait_texture(str(p.get("character", "")), str(p.get("expression", "")))
	var base := tex.get_size() if tex else SILHOUETTE_SIZE
	var s := base * float(p.get("scale", 1.0))
	var foot := Vector2(float(p.get("x", 640.0)), float(p.get("y", 720.0))) + ref_offset()
	return Rect2(foot.x - s.x / 2.0, foot.y - s.y, s.x, s.y)


func box_rect() -> Rect2:
	return Rect2(_box.position, _box.size)


func _process(delta: float) -> void:
	_time += delta
	if _revealing:
		_shown += delta * CHARS_PER_SECOND
		if _shown >= _text.get_total_character_count():
			complete()
		else:
			_text.visible_characters = int(_shown)
	_arrow.visible = not _revealing
	_arrow.modulate.a = 0.55 + 0.45 * sin(_time * 5.0)


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		advance_requested.emit()
		accept_event()


func _build() -> void:
	_dim = ColorRect.new()
	_dim.color = DIM
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dim)

	_portraits_layer = Control.new()
	_portraits_layer.name = "Portraits"
	_portraits_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_portraits_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portraits_layer.draw.connect(_draw_portraits)
	add_child(_portraits_layer)

	_box = Panel.new()
	_box.name = "Box"
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := HudSkin.box(BOX_BG, Color(HudSkin.BRASS, 0.75), 2, 10, 0.0)
	sb.shadow_color = Color(0, 0, 0, 0.3)
	sb.shadow_size = 8
	_box.add_theme_stylebox_override("panel", sb)
	add_child(_box)

	_text = Label.new()
	_text.name = "Text"
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_text.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING   # palavras não pulam de linha
	_text.add_theme_font_size_override("font_size", 23)
	_text.add_theme_constant_override("line_spacing", 4)
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(_text)

	_name_plate = PanelContainer.new()
	_name_plate.name = "NamePlate"
	_name_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(_name_plate)
	_name_label = Label.new()
	_name_label.add_theme_font_size_override("font_size", 19)
	_name_plate.add_child(_name_label)

	_arrow = Control.new()
	_arrow.name = "Arrow"
	_arrow.size = Vector2(18, 12)
	_arrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arrow.draw.connect(func():
		_arrow.draw_colored_polygon(PackedVector2Array([Vector2(0, 0), Vector2(18, 0), Vector2(9, 12)]), HudSkin.BRASS))
	_box.add_child(_arrow)

	_skip = Button.new()
	_skip.name = "SkipButton"
	_skip.text = "Pular »"
	_skip.focus_mode = Control.FOCUS_NONE
	_skip.size = Vector2(96, 30)
	_skip.add_theme_font_size_override("font_size", 14)
	_skip.add_theme_color_override("font_color", HudSkin.CREAM)
	_skip.add_theme_stylebox_override("normal", HudSkin.button_style(HudSkin.WOOD_LIGHT))
	_skip.add_theme_stylebox_override("hover", HudSkin.button_style(HudSkin.WOOD_LIGHT.lightened(0.12)))
	_skip.add_theme_stylebox_override("pressed", HudSkin.button_style(HudSkin.WOOD, true))
	_skip.pressed.connect(func(): skip_requested.emit())
	_box.add_child(_skip)


func _layout() -> void:
	var w := minf(BOX_WIDTH, size.x - 40.0)
	_box.position = Vector2((size.x - w) / 2.0, size.y - BOX_HEIGHT - BOX_BOTTOM_GAP)
	_box.size = Vector2(w, BOX_HEIGHT)
	_text.position = Vector2(30, 32)
	_text.size = Vector2(w - 60, BOX_HEIGHT - 50)
	_name_plate.position = Vector2(24, -20)
	_arrow.position = Vector2(w - 40, BOX_HEIGHT - 26)
	_skip.position = Vector2(w - _skip.size.x - 18, -16)
	_portraits_layer.queue_redraw()


func _draw_portraits() -> void:
	for i in portraits.size():
		var p: Dictionary = portraits[i]
		var id := str(p.get("character", ""))
		var tint := Color.WHITE if speaker_id == "" or id == speaker_id else OTHER_TINT
		var r := portrait_rect(i)
		var tex := StoryAssets.portrait_texture(id, str(p.get("expression", "")))
		var flip := bool(p.get("flip", false))
		if tex:
			var dst := Rect2(r.position + Vector2(r.size.x, 0), Vector2(-r.size.x, r.size.y)) if flip else r
			_portraits_layer.draw_texture_rect(tex, dst, false, tint)
		else:
			var c: Dictionary = characters.get(id, {})
			_draw_silhouette(r, tint, str(c.get("name", id)))


## Silhueta provisória (busto genérico) enquanto o personagem não tem imagem.
func _draw_silhouette(r: Rect2, tint: Color, label: String) -> void:
	var ci := _portraits_layer
	var w := r.size.x
	var h := r.size.y
	var fill := Color(0.26, 0.28, 0.35) * tint
	var ink := Color(HudSkin.INK, 0.95)
	var head_c := r.position + Vector2(w * 0.5, h * 0.24)
	var head_r := w * 0.17
	var body := PackedVector2Array([
		r.position + Vector2(w * 0.06, h), r.position + Vector2(w * 0.12, h * 0.62),
		r.position + Vector2(w * 0.30, h * 0.47), r.position + Vector2(w * 0.42, h * 0.43),
		r.position + Vector2(w * 0.58, h * 0.43), r.position + Vector2(w * 0.70, h * 0.47),
		r.position + Vector2(w * 0.88, h * 0.62), r.position + Vector2(w * 0.94, h)])
	ci.draw_colored_polygon(body, fill)
	ci.draw_polyline(body, ink, 3.0, true)
	ci.draw_rect(Rect2(head_c + Vector2(-w * 0.07, head_r * 0.6), Vector2(w * 0.14, h * 0.12)), fill)
	ci.draw_circle(head_c, head_r + 2.0, ink)
	ci.draw_circle(head_c, head_r, fill)
	var q := Color(HudSkin.CREAM_DARK, 0.5) * tint
	ci.draw_string(_font, head_c + Vector2(-head_r, head_r * 0.35), "?", HORIZONTAL_ALIGNMENT_CENTER, head_r * 2.0, int(head_r * 1.1), q)
	if label != "":
		ci.draw_string(_font, r.position + Vector2(0, h * 0.62), label, HORIZONTAL_ALIGNMENT_CENTER, w, 18, q)
