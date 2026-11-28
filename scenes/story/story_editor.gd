class_name StoryEditor
extends CanvasLayer
## Editor de história (F2), por cima do jogo rodando. Só existe quando o jogo é
## aberto pela pasta do projeto (o .exe e a versão web não têm o editor).
##
## - Painel da esquerda: momentos (quando a conversa acontece) e personagens.
## - Barra de cima: falas, quem fala, retratos, expressão, testar e salvar.
## - A caixa de fala é a do jogo: clique nela e escreva.
## - Retratos: arraste para mover, roda do mouse muda o tamanho.
## - Ctrl+S salva em story/story.json; F2 ou ESC fecha (o que não foi salvo
##   continua valendo até fechar o jogo).

## Tecla que abre e fecha o editor (o F8 é o "Parar" do Godot).
const TOGGLE_KEY := KEY_F2

## Testes: finge que é o jogo exportado (sem editor).
static var simulate_export := false

@export var director_path: NodePath = NodePath("../StoryDirector")
@export var player_path: NodePath = NodePath("../StoryPlayer")
@export var game_path: NodePath = NodePath("../Game")
@export var float_path: NodePath = NodePath("../FloatMode")

const PANEL_W := 300.0
const FONT := 14
const PANEL_BG := Color(0.06, 0.07, 0.09, 0.98)
const SPREAD_X := [330.0, 950.0, 640.0]   # onde nasce o 1º, 2º e 3º retrato

var is_open: bool = false
var data: StoryData
var moment_index: int = -1
var line_index: int = 0
var portrait_index: int = -1
var dirty: bool = false

var _root: Control
var _view: DialogueView
var _overlay: Control
var _text: TextEdit
var _left: PanelContainer
var _top: PanelContainer
var _moment_list: ItemList
var _type_option: OptionButton
var _station_label: Label
var _station_option: OptionButton
var _percent_row: HBoxContainer
var _percent: SpinBox
var _use_train: Button
var _trigger_box: VBoxContainer
var _char_list: ItemList
var _char_name: LineEdit
var _char_color: ColorPickerButton
var _char_folder: Label
var _line_label: Label
var _speaker_option: OptionButton
var _add_char_option: OptionButton
var _expr_option: OptionButton
var _status: Label
var _line_tools: Array[Control] = []
var _portrait_tools: Array[Control] = []
var _updating := false
var _dragging := false
var _drag_delta := Vector2.ZERO
var _testing := false


static func is_available() -> bool:
	return OS.has_feature("editor") and not simulate_export


func _ready() -> void:
	if not is_available():
		queue_free()
		return
	layer = 18   # acima da conversa (16), abaixo do menu de opções (20)
	_build()
	_root.visible = false


func _director() -> StoryDirector:
	return get_node_or_null(director_path) as StoryDirector


func _player() -> StoryPlayer:
	return get_node_or_null(player_path) as StoryPlayer


func _route() -> StationTracker:
	var game := get_node_or_null(game_path)
	return game.state.route if game else null


# ---------------------------------------------------------------------------
# Abrir, fechar, salvar, testar
# ---------------------------------------------------------------------------

func toggle() -> void:
	if is_open:
		close()
	else:
		open()


func open() -> void:
	var fm := get_node_or_null(float_path)
	if is_open or (fm and fm.active) or _director() == null:
		return
	data = _director().data
	is_open = true
	_root.visible = true
	if _player():
		_player().set_hold(true)
	if moment_index >= data.moments.size():
		moment_index = data.moments.size() - 1
	if moment_index < 0 and not data.moments.is_empty():
		moment_index = 0
	_refresh_all()


func close() -> void:
	if not is_open:
		return
	is_open = false
	_dragging = false
	_text.release_focus()
	_root.visible = false
	_director().set_data(data)   # o jogo já usa o que foi editado
	if _player():
		_player().set_hold(false)


func save() -> Error:
	var path := _director().story_path
	var err := data.save_file(path)
	_director().set_data(data)
	if err == OK:
		dirty = false
		_set_status("Salvo em %s" % path.trim_prefix("res://"), false)
	else:
		_set_status("Erro ao salvar (%s)" % error_string(err), true)
	return err


## Toca o momento selecionado como o jogador veria; o editor volta no fim.
func test_moment() -> void:
	var m := _moment()
	if m.is_empty() or _player() == null:
		return
	_testing = true
	close()
	EventBus.story_finished.connect(_on_test_finished, CONNECT_ONE_SHOT)
	_player().play(m, data.characters)


func _on_test_finished(_id: String) -> void:
	if _testing:
		_testing = false
		open()


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == TOGGLE_KEY:
		toggle()
		get_viewport().set_input_as_handled()
	elif is_open and key.keycode == KEY_ESCAPE:
		close()
		get_viewport().set_input_as_handled()   # não abre o menu de opções
	elif is_open and key.keycode == KEY_S and key.ctrl_pressed:
		save()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# Dados selecionados
# ---------------------------------------------------------------------------

func _moment() -> Dictionary:
	return data.moments[moment_index] if moment_index >= 0 and moment_index < data.moments.size() else {}


func _lines() -> Array:
	var m := _moment()
	return m["lines"] if not m.is_empty() else []


func _line() -> Dictionary:
	var lines := _lines()
	return lines[line_index] if line_index >= 0 and line_index < lines.size() else {}


func _portraits() -> Array:
	var l := _line()
	return l["portraits"] if not l.is_empty() else []


func _changed() -> void:
	dirty = true
	_set_status("Alterações não salvas (Ctrl+S)", true)


func _set_status(text: String, warn: bool) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", Color(1.0, 0.62, 0.3) if warn else Color(0.6, 0.85, 0.55))


# ---------------------------------------------------------------------------
# Momentos
# ---------------------------------------------------------------------------

func add_moment() -> void:
	var r := _route()
	var station := clampi(r.reached_count, 0, r.station_count() - 1) if r else 0
	data.moments.append({"id": StoryData.new_id(), "trigger": {"type": "arrive", "station": station},
		"lines": [{"speaker": "", "text": "", "portraits": []}]})
	moment_index = data.moments.size() - 1
	line_index = 0
	portrait_index = -1
	_changed()
	_refresh_all()


func delete_moment() -> void:
	if _moment().is_empty():
		return
	data.moments.remove_at(moment_index)
	moment_index = mini(moment_index, data.moments.size() - 1)
	line_index = 0
	portrait_index = -1
	_changed()
	_refresh_all()


func _on_moment_selected(i: int) -> void:
	moment_index = i
	line_index = 0
	portrait_index = -1
	_refresh_all()


func _on_type_selected(idx: int) -> void:
	if _updating or _moment().is_empty():
		return
	var old: Dictionary = _moment()["trigger"]
	var type: String = StoryData.TRIGGERS[idx]
	var t := {"type": type}
	if type != "start":
		t["station"] = int(old.get("station", 0))
	if type == "point":
		t["percent"] = float(old.get("percent", 50.0))
	_moment()["trigger"] = t
	_changed()
	_refresh_moment_fields()
	_refresh_moment_list()


func _on_station_selected(idx: int) -> void:
	if _updating or _moment().is_empty():
		return
	_moment()["trigger"]["station"] = idx
	_changed()
	_refresh_moment_list()


func _on_percent_changed(value: float) -> void:
	if _updating or _moment().is_empty():
		return
	_moment()["trigger"]["percent"] = clampf(value, StoryData.MIN_PERCENT, 100.0)
	_changed()
	_refresh_moment_list()


## Ponto do trecho exatamente onde o trem está agora.
func use_train_position() -> void:
	var game := get_node_or_null(game_path)
	if _moment().is_empty() or game == null:
		return
	var st: GameState = game.state
	if st.route.is_complete():
		_set_status("A rota acabou: não há trecho à frente", true)
		return
	var pct := clampf(snappedf(st.route.progress(st.train.distance_m) * 100.0, 0.1), StoryData.MIN_PERCENT, 100.0)
	_moment()["trigger"] = {"type": "point", "station": st.route.reached_count, "percent": pct}
	_changed()
	_refresh_moment_fields()
	_refresh_moment_list()
	_set_status("Ponto onde o trem está. Nesta partida ele já passou daqui: use Testar.", true)


# ---------------------------------------------------------------------------
# Falas
# ---------------------------------------------------------------------------

func go_line(delta: int) -> void:
	var n := _lines().size()
	if n == 0:
		return
	line_index = clampi(line_index + delta, 0, n - 1)
	portrait_index = -1
	_refresh_line()


## Nova fala depois da atual: mesmos retratos nas mesmas posições.
func add_line() -> void:
	if _moment().is_empty():
		return
	var cur := _line()
	var l := {"speaker": cur.get("speaker", ""), "text": "", "portraits": (cur.get("portraits", []) as Array).duplicate(true)}
	_lines().insert(line_index + 1, l)
	line_index += 1
	_changed()
	_refresh_line()
	_refresh_moment_list()
	_text.grab_focus()


func delete_line() -> void:
	var lines := _lines()
	if lines.is_empty():
		return
	if lines.size() == 1:
		lines[0]["text"] = ""
	else:
		lines.remove_at(line_index)
		line_index = mini(line_index, lines.size() - 1)
	portrait_index = -1
	_changed()
	_refresh_line()
	_refresh_moment_list()


func move_line(delta: int) -> void:
	var lines := _lines()
	var to := line_index + delta
	if to < 0 or to >= lines.size():
		return
	var l = lines[line_index]
	lines[line_index] = lines[to]
	lines[to] = l
	line_index = to
	_changed()
	_refresh_line()


func _on_text_changed() -> void:
	if _updating or _line().is_empty():
		return
	_line()["text"] = _text.text
	_changed()


func _on_speaker_selected(idx: int) -> void:
	if _updating or _line().is_empty():
		return
	_line()["speaker"] = "" if idx == 0 else _char_ids()[idx - 1]
	_changed()
	_refresh_preview()


# ---------------------------------------------------------------------------
# Retratos
# ---------------------------------------------------------------------------

func add_portrait(character_id: String = "") -> void:
	var ids := _char_ids()
	if character_id == "":
		if ids.is_empty() or _add_char_option.selected < 0:
			_set_status("Crie um personagem primeiro (painel da esquerda)", true)
			return
		character_id = ids[_add_char_option.selected]
	var ps := _portraits()
	if _line().is_empty():
		return
	if ps.size() >= StoryData.MAX_PORTRAITS:
		_set_status("No máximo %d retratos por fala" % StoryData.MAX_PORTRAITS, true)
		return
	var p := {"character": character_id, "expression": StoryAssets.DEFAULT_EXPRESSION,
		"x": SPREAD_X[ps.size()], "y": DialogueView.REF_SIZE.y, "scale": 1.0, "flip": ps.size() == 1}
	var tex := StoryAssets.portrait_texture(character_id, StoryAssets.DEFAULT_EXPRESSION)
	if tex and tex.get_height() > 0:
		p["scale"] = snappedf(620.0 / tex.get_height(), 0.01)   # cabe na tela
	ps.append(p)
	portrait_index = ps.size() - 1
	_changed()
	_refresh_line()


func remove_portrait() -> void:
	var ps := _portraits()
	if portrait_index < 0 or portrait_index >= ps.size():
		return
	ps.remove_at(portrait_index)
	portrait_index = -1
	_changed()
	_refresh_line()


func flip_portrait() -> void:
	var ps := _portraits()
	if portrait_index < 0 or portrait_index >= ps.size():
		return
	ps[portrait_index]["flip"] = not bool(ps[portrait_index]["flip"])
	_changed()
	_refresh_preview()


func scale_portrait(i: int, factor: float) -> void:
	var ps := _portraits()
	if i < 0 or i >= ps.size():
		return
	ps[i]["scale"] = clampf(snappedf(float(ps[i]["scale"]) * factor, 0.01), 0.1, 4.0)
	_changed()
	_refresh_preview()


func _on_expr_selected(idx: int) -> void:
	var ps := _portraits()
	if _updating or portrait_index < 0 or portrait_index >= ps.size():
		return
	ps[portrait_index]["expression"] = _expr_option.get_item_text(idx)
	_changed()
	_refresh_preview()


func reload_images() -> void:
	StoryAssets.clear_cache()
	_refresh_line()
	_set_status("Imagens recarregadas", false)


## Retrato debaixo do mouse (o de cima primeiro), ou -1.
func portrait_at(pos: Vector2) -> int:
	for i in range(_view.portraits.size() - 1, -1, -1):
		if _view.portrait_rect(i).has_point(pos):
			return i
	return -1


func _on_root_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb:
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_text.release_focus()
				portrait_index = portrait_at(mb.position)
				_dragging = portrait_index >= 0
				if _dragging:
					var p: Dictionary = _portraits()[portrait_index]
					_drag_delta = Vector2(float(p["x"]), float(p["y"])) + _view.ref_offset() - mb.position
				_refresh_portrait_tools()
				_overlay.queue_redraw()
			else:
				_dragging = false
		elif mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			var i := portrait_at(mb.position)
			if i < 0:
				i = portrait_index
			if i >= 0:
				portrait_index = i
				scale_portrait(i, 1.05 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.05)
				_refresh_portrait_tools()
		_root.accept_event()
		return
	var mm := event as InputEventMouseMotion
	if mm and _dragging and portrait_index >= 0 and portrait_index < _portraits().size():
		var foot := mm.position + _drag_delta - _view.ref_offset()
		var p: Dictionary = _portraits()[portrait_index]
		p["x"] = roundf(foot.x)
		p["y"] = roundf(foot.y)
		_changed()
		_refresh_preview()
		_root.accept_event()


# ---------------------------------------------------------------------------
# Personagens
# ---------------------------------------------------------------------------

func _char_ids() -> Array:
	var ids := data.characters.keys()
	ids.sort()
	return ids


func _selected_char() -> String:
	var sel := _char_list.get_selected_items()
	var ids := _char_ids()
	return ids[sel[0]] if not sel.is_empty() and sel[0] < ids.size() else ""


func add_character(char_name: String = "") -> String:
	char_name = char_name.strip_edges()
	if char_name == "":
		char_name = _char_name.text.strip_edges()
	if char_name == "":
		char_name = "Personagem"
	var base := slug(char_name)
	var id := base
	var n := 2
	while data.characters.has(id):
		id = "%s_%d" % [base, n]
		n += 1
	data.characters[id] = {"name": char_name, "color": "#" + _char_color.color.to_html(false)}
	_changed()
	_refresh_characters(id)
	_refresh_line()
	return id


func delete_character() -> void:
	var id := _selected_char()
	if id == "":
		return
	data.characters.erase(id)
	for m in data.moments:
		for l in m["lines"]:
			if l["speaker"] == id:
				l["speaker"] = ""
			l["portraits"] = (l["portraits"] as Array).filter(func(p): return p["character"] != id)
	portrait_index = -1
	_changed()
	_refresh_characters("")
	_refresh_line()


func open_character_folder() -> void:
	var id := _selected_char()
	if id == "":
		return
	var dir := ProjectSettings.globalize_path(StoryAssets.CHARACTERS_DIR.path_join(id))
	DirAccess.make_dir_recursive_absolute(dir)
	OS.shell_open(dir)


func _on_char_selected(_i: int) -> void:
	var id := _selected_char()
	_updating = true
	if id != "":
		var c: Dictionary = data.characters[id]
		_char_name.text = str(c["name"])
		_char_color.color = StoryAssets.parse_color(c.get("color", ""), DialogueView.DEFAULT_NAME_COLOR)
		_char_folder.text = "Imagens: story/characters/%s/\n(um PNG por expressão, ex.: normal.png)" % id
	else:
		_char_folder.text = "Escreva o nome e clique em + Personagem"
	_updating = false


func _on_char_name_changed(text: String) -> void:
	var id := _selected_char()
	if _updating or id == "" or text.strip_edges() == "":
		return
	data.characters[id]["name"] = text.strip_edges()
	_changed()
	_refresh_characters(id, false)
	_refresh_preview()


func _on_char_color_changed(color: Color) -> void:
	var id := _selected_char()
	if _updating or id == "":
		return
	data.characters[id]["color"] = "#" + color.to_html(false)
	_changed()
	_refresh_preview()


## Nome de pasta a partir do nome do personagem ("João Cinza" -> "joao_cinza").
static func slug(text: String) -> String:
	var from := "áàâãäéèêëíìîïóòôõöúùûüçñ"
	var to := "aaaaaeeeeiiiiooooouuuucn"
	var out := ""
	for ch in text.to_lower():
		var k := from.find(ch)
		if k >= 0:
			ch = to[k]
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
		elif not out.ends_with("_"):
			out += "_"
	out = out.strip_edges().trim_prefix("_").trim_suffix("_")
	return out if out != "" else "personagem"


static func expressions_of(character_id: String) -> Array:
	var list := [StoryAssets.DEFAULT_EXPRESSION]
	var dir := StoryAssets.CHARACTERS_DIR.path_join(character_id)
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			if f.get_extension().to_lower() == "png":
				var e := f.get_basename()
				if not e in list:
					list.append(e)
	return list


# ---------------------------------------------------------------------------
# Atualizar a tela
# ---------------------------------------------------------------------------

func _refresh_all() -> void:
	_refresh_moment_list()
	_refresh_moment_fields()
	_refresh_characters(_selected_char())
	_refresh_line()


func _refresh_moment_list() -> void:
	var r := _route()
	_moment_list.clear()
	for i in data.moments.size():
		var m: Dictionary = data.moments[i]
		_moment_list.add_item("%d. %s  (%d)" % [i + 1, StoryData.describe(m["trigger"], r), (m["lines"] as Array).size()])
	if moment_index >= 0 and moment_index < data.moments.size():
		_moment_list.select(moment_index)


func _refresh_moment_fields() -> void:
	_updating = true
	var m := _moment()
	_trigger_box.visible = not m.is_empty()
	if not m.is_empty():
		var t: Dictionary = m["trigger"]
		_type_option.select(StoryData.TRIGGERS.find(t["type"]))
		var has_station: bool = t["type"] != "start"
		_station_label.visible = has_station
		_station_option.visible = has_station
		_station_label.text = "Até a estação:" if t["type"] == "point" else "Estação:"
		if has_station:
			_station_option.select(clampi(int(t["station"]), 0, _station_option.item_count - 1))
		_percent_row.visible = t["type"] == "point"
		if t["type"] == "point":
			_percent.value = float(t["percent"])
	_updating = false


func _refresh_characters(select_id: String, rebuild_options: bool = true) -> void:
	var ids := _char_ids()
	_char_list.clear()
	for id in ids:
		_char_list.add_item(str(data.characters[id]["name"]))
		_char_list.set_item_custom_fg_color(_char_list.item_count - 1, StoryAssets.parse_color(data.characters[id].get("color", ""), DialogueView.DEFAULT_NAME_COLOR))
	var k := ids.find(select_id)
	if k >= 0:
		_char_list.select(k)
	_on_char_selected(k)
	if rebuild_options:
		var keep := _add_char_option.selected
		_add_char_option.clear()
		for id in ids:
			_add_char_option.add_item(str(data.characters[id]["name"]))
		if not ids.is_empty():
			_add_char_option.select(clampi(k if k >= 0 else keep, 0, ids.size() - 1))


func _refresh_line() -> void:
	var lines := _lines()
	var has := not lines.is_empty()
	for c in _line_tools:
		c.visible = has
	_text.visible = has
	_line_label.text = "Fala %d de %d" % [line_index + 1, lines.size()] if has else "Crie um momento (+ Momento)"
	_updating = true
	_speaker_option.clear()
	_speaker_option.add_item("Narrador")
	for id in _char_ids():
		_speaker_option.add_item(str(data.characters[id]["name"]))
	if has:
		var sp := str(_line().get("speaker", ""))
		_speaker_option.select(_char_ids().find(sp) + 1 if sp != "" else 0)
		if _text.text != str(_line()["text"]):
			_text.text = str(_line()["text"])
	_updating = false
	_refresh_portrait_tools()
	_refresh_preview()


func _refresh_portrait_tools() -> void:
	var ps := _portraits()
	if portrait_index >= ps.size():
		portrait_index = -1
	var sel := portrait_index >= 0
	for c in _portrait_tools:
		c.visible = sel
	_updating = true
	_expr_option.clear()
	if sel:
		var p: Dictionary = ps[portrait_index]
		var exprs := expressions_of(str(p["character"]))
		if not str(p["expression"]) in exprs:
			exprs.append(str(p["expression"]))
		for e in exprs:
			_expr_option.add_item(e)
		_expr_option.select(exprs.find(str(p["expression"])))
	_updating = false
	_overlay.queue_redraw()


func _refresh_preview() -> void:
	var l := _line()
	if l.is_empty():
		_view.visible = false
		_overlay.queue_redraw()
		return
	_view.visible = true
	var shown := l.duplicate(true)
	shown["text"] = ""   # o texto fica no campo de escrever por cima da caixa
	_view.show_line(shown, data.characters, true)
	_overlay.queue_redraw()


func _draw_overlay() -> void:
	var ps := _portraits()
	if portrait_index < 0 or portrait_index >= ps.size() or not _view.visible:
		return
	var r := _view.portrait_rect(portrait_index)
	_overlay.draw_rect(r, Color(HudSkin.BRASS, 0.9), false, 2.0)
	var who := str(data.characters.get(ps[portrait_index]["character"], {}).get("name", "?"))
	var label := who + "  ·  " + str(roundi(float(ps[portrait_index]["scale"]) * 100.0)) + "%"
	_overlay.draw_string(ThemeDB.fallback_font, r.position + Vector2(6, 18), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, HudSkin.BRASS)


func _layout() -> void:
	var s := _root.size
	_left.position = Vector2(8, 8)
	_left.size = Vector2(PANEL_W, maxf(300.0, s.y - DialogueView.BOX_HEIGHT - DialogueView.BOX_BOTTOM_GAP - 40.0))
	_top.position = Vector2(PANEL_W + 16, 8)
	_top.size = Vector2(s.x - PANEL_W - 24, 0)
	var box := _view.box_rect()
	_text.position = box.position + Vector2(24, 26)
	_text.size = box.size - Vector2(48, 36)


# ---------------------------------------------------------------------------
# Montagem da interface
# ---------------------------------------------------------------------------

func _build() -> void:
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.theme = HudSkin.make_theme("inicio")
	_root.gui_input.connect(_on_root_input)
	add_child(_root)

	_view = DialogueView.new()
	_view.name = "Preview"
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_view)
	_view.get_node("Box/SkipButton").visible = false

	_overlay = Control.new()
	_overlay.name = "Overlay"
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_overlay)
	_root.add_child(_overlay)

	_text = TextEdit.new()
	_text.name = "LineText"
	_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_text.placeholder_text = "Clique aqui e escreva a fala..."
	_text.add_theme_font_size_override("font_size", 23)
	_text.add_theme_color_override("font_color", HudSkin.CREAM)
	_text.add_theme_color_override("font_placeholder_color", Color(HudSkin.CREAM_DARK, 0.6))
	_text.add_theme_color_override("caret_color", HudSkin.BRASS)
	for st in ["normal", "focus", "read_only"]:
		_text.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	_text.text_changed.connect(_on_text_changed)
	_root.add_child(_text)

	_build_left()
	_build_top()
	_root.resized.connect(_layout)
	_layout.call_deferred()


func _panel() -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", HudSkin.box(PANEL_BG, Color(HudSkin.BRASS, 0.8), 2, 8, 10.0))
	_root.add_child(p)
	return p


func _label(text: String, size: int = FONT, color: Color = HudSkin.CREAM) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _button(text: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", FONT)
	b.pressed.connect(action)
	return b


func _option() -> OptionButton:
	var o := OptionButton.new()
	o.focus_mode = Control.FOCUS_NONE
	o.add_theme_font_size_override("font_size", FONT)
	o.fit_to_longest_item = false
	return o


func _row(parent: Control, children: Array) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	for c in children:
		h.add_child(c)
	parent.add_child(h)
	return h


func _build_left() -> void:
	_left = _panel()
	_left.name = "LeftPanel"
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_left.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 6)
	scroll.add_child(v)
	v.add_child(_label("EDITOR DE HISTÓRIA", 18, HudSkin.BRASS))
	v.add_child(_label("MOMENTOS (quando a conversa acontece)", 12, HudSkin.CREAM_DARK))
	_moment_list = ItemList.new()
	_moment_list.name = "MomentList"
	_moment_list.custom_minimum_size = Vector2(0, 84)
	_moment_list.add_theme_font_size_override("font_size", 13)
	_moment_list.item_selected.connect(_on_moment_selected)
	v.add_child(_moment_list)
	_row(v, [_button("+ Momento", add_moment), _button("Apagar momento", delete_moment)])

	_trigger_box = VBoxContainer.new()
	_trigger_box.add_theme_constant_override("separation", 4)
	v.add_child(_trigger_box)
	_type_option = _option()
	_type_option.name = "TypeOption"
	for t in StoryData.TRIGGERS:
		_type_option.add_item(StoryData.TRIGGER_NAMES[t])
	_type_option.item_selected.connect(_on_type_selected)
	_row(_trigger_box, [_label("Quando:"), _type_option])
	_station_label = _label("Estação:")
	_station_option = _option()
	_station_option.name = "StationOption"
	_station_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var r := _route()
	if r:
		for i in r.station_count():
			_station_option.add_item("%d. %s" % [i + 1, r.station_name(i)])
	_station_option.item_selected.connect(_on_station_selected)
	_row(_trigger_box, [_station_label, _station_option])
	_percent = SpinBox.new()
	_percent.name = "Percent"
	_percent.min_value = StoryData.MIN_PERCENT
	_percent.max_value = 100.0
	_percent.step = 0.1
	_percent.suffix = "%"
	_percent.value_changed.connect(_on_percent_changed)
	_percent_row = _row(_trigger_box, [_label("Ponto do caminho:"), _percent])
	_use_train = _button("Usar posição atual do trem", use_train_position)
	_trigger_box.add_child(_use_train)

	v.add_child(HSeparator.new())
	v.add_child(_label("PERSONAGENS", 12, HudSkin.CREAM_DARK))
	_char_list = ItemList.new()
	_char_list.name = "CharList"
	_char_list.custom_minimum_size = Vector2(0, 52)
	_char_list.add_theme_font_size_override("font_size", 13)
	_char_list.item_selected.connect(_on_char_selected)
	v.add_child(_char_list)
	_char_name = LineEdit.new()
	_char_name.name = "CharName"
	_char_name.placeholder_text = "Nome do personagem"
	_char_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_char_name.add_theme_font_size_override("font_size", FONT)
	_char_name.text_changed.connect(_on_char_name_changed)
	_char_color = ColorPickerButton.new()
	_char_color.name = "CharColor"
	_char_color.color = DialogueView.DEFAULT_NAME_COLOR
	_char_color.edit_alpha = false
	_char_color.custom_minimum_size = Vector2(40, 30)
	_char_color.color_changed.connect(_on_char_color_changed)
	_row(v, [_char_name, _char_color])
	_row(v, [_button("+ Personagem", func(): add_character()), _button("Abrir pasta", open_character_folder), _button("Apagar", delete_character)])
	_char_folder = _label("", 11, HudSkin.CREAM_DARK)
	_char_folder.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_char_folder)


func _build_top() -> void:
	_top = _panel()
	_top.name = "TopBar"
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_top.add_child(v)
	_line_label = _label("", 15, HudSkin.BRASS)
	_line_label.custom_minimum_size = Vector2(110, 0)
	_speaker_option = _option()
	_speaker_option.name = "SpeakerOption"
	_speaker_option.custom_minimum_size = Vector2(150, 0)
	_speaker_option.item_selected.connect(_on_speaker_selected)
	var speaker_label := _label("Quem fala:")
	var tools := [_button("<", go_line.bind(-1)), _line_label, _button(">", go_line.bind(1)),
		_button("+ Fala", add_line), _button("Apagar fala", delete_line),
		_button("Subir", move_line.bind(-1)), _button("Descer", move_line.bind(1)), speaker_label, _speaker_option]
	_row(v, tools)
	for c in tools:
		if c != _line_label:
			_line_tools.append(c)

	_add_char_option = _option()
	_add_char_option.name = "AddCharOption"
	_add_char_option.custom_minimum_size = Vector2(140, 0)
	_expr_option = _option()
	_expr_option.name = "ExprOption"
	_expr_option.custom_minimum_size = Vector2(110, 0)
	_expr_option.item_selected.connect(_on_expr_selected)
	var add_label := _label("Retrato:")
	var add_btn := _button("+ Retrato", func(): add_portrait())
	var rm := _button("Remover", remove_portrait)
	var flip := _button("Espelhar", flip_portrait)
	var expr_label := _label("Expressão:")
	_row(v, [add_label, _add_char_option, add_btn, rm, flip, expr_label, _expr_option, _button("Recarregar imagens", reload_images)])
	_line_tools.append_array([add_label, _add_char_option, add_btn])
	_portrait_tools.append_array([rm, flip, expr_label, _expr_option])

	var hint := _label("Arraste os retratos · roda do mouse muda o tamanho · F2 ou ESC fecha", 12, HudSkin.CREAM_DARK)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status = _label("", 13)
	var test := _button("Testar momento", test_moment)
	var save_btn := _button("Salvar (Ctrl+S)", func(): save())
	_row(v, [hint, _status, test, save_btn])
	_line_tools.append(test)
