class_name StoryEditor
extends CanvasLayer
## Editor de história (F2), por cima do jogo rodando. Só existe quando o jogo é
## aberto pela pasta do projeto (o .exe e a versão web não têm o editor).
##
## Três abas, uma tarefa por vez:
## 1. Quando: mapa da viagem. Clique na linha para criar uma conversa naquele
##    ponto, arraste o marcador para mudar, clique numa estação para conversa na
##    chegada ou na partida.
## 2. Personagens: nome, cor e as imagens ("Escolher imagem" ou arrastar o
##    arquivo do Explorer para a janela). A imagem é copiada para
##    story/characters/<personagem>/<expressão>.png.
## 3. Falas: a caixa de fala do jogo (clique e escreva) e os retratos (arraste
##    para mover, roda do mouse muda o tamanho).
## Ctrl+S salva em story/story.json; F2 ou ESC fecha (o que não foi salvo
## continua valendo até fechar o jogo). Com o editor aberto a HUD some.

## Tecla que abre e fecha o editor (o F8 é o "Parar" do Godot).
const TOGGLE_KEY := KEY_F2

## Testes: finge que é o jogo exportado (sem editor).
static var simulate_export := false

@export var director_path: NodePath = NodePath("../StoryDirector")
@export var player_path: NodePath = NodePath("../StoryPlayer")
@export var game_path: NodePath = NodePath("../Game")
@export var float_path: NodePath = NodePath("../FloatMode")
@export var hud_path: NodePath = NodePath("../HUD")

enum Tab { WHEN, CHARACTERS, LINES }
const TAB_NAMES := ["1. Quando", "2. Personagens", "3. Falas"]

const FONT := 14
const PANEL_BG := Color(0.06, 0.07, 0.09, 0.98)
const BACKDROP := Color(0.03, 0.035, 0.05, 0.88)
const SPREAD_X := [330.0, 950.0, 640.0]   # onde nasce o 1º, 2º e 3º retrato
const IMAGE_TYPES := ["png", "jpg", "jpeg", "webp"]
const NAME_COLORS := ["#e2a23a", "#7fa8d0", "#d08a94", "#8fbf7a", "#b48ad8", "#d8c27a"]
const SILHOUETTE_H := 560.0

var is_open: bool = false
var tab: int = Tab.WHEN
var data: StoryData
var moment_index: int = -1
var line_index: int = 0
var portrait_index: int = -1
var dirty: bool = false

var _root: Control
var _backdrop: ColorRect
var _view: DialogueView
var _overlay: Control
var _text: TextEdit
var _header: PanelContainer
var _tab_buttons: Array[Button] = []
var _status: Label
# aba Quando
var _when_page: PanelContainer
var _map: RouteMap
var _when_info: Label
var _when_warn: Label
var _percent_row: HBoxContainer
var _percent: SpinBox
var _moment_tools: Array[Control] = []
var _moment_list: ItemList
var _station_menu: PopupMenu
var _menu_station := -1
# aba Personagens
var _char_page: PanelContainer
var _char_list: ItemList
var _new_char_name: LineEdit
var _char_detail: VBoxContainer
var _char_empty: Label
var _char_name: LineEdit
var _char_color: ColorPickerButton
var _expr_flow: HFlowContainer
var _expr_name: LineEdit
var _file_dialog: FileDialog
# aba Falas
var _lines_bar: PanelContainer
var _moment_option: OptionButton
var _line_label: Label
var _speaker_option: OptionButton
var _add_char_option: OptionButton
var _expr_option: OptionButton
var _line_tools: Array[Control] = []
var _portrait_tools: Array[Control] = []

var _confirm: ConfirmationDialog
var _confirm_action: Callable
var _hud_was_visible := true
var _updating := false
var _dragging := false
var _drag_delta := Vector2.ZERO
var _testing := false
var _map_timer := 0.0


static func is_available() -> bool:
	return OS.has_feature("editor") and not simulate_export


func _ready() -> void:
	if not is_available():
		queue_free()
		return
	layer = 18   # acima da conversa (16), abaixo do menu de opções (20)
	_build()
	_root.visible = false
	get_window().files_dropped.connect(_on_files_dropped)
	set_process(false)


func _director() -> StoryDirector:
	return get_node_or_null(director_path) as StoryDirector


func _player() -> StoryPlayer:
	return get_node_or_null(player_path) as StoryPlayer


func _state() -> GameState:
	var game := get_node_or_null(game_path)
	return game.state if game else null


func _route() -> StationTracker:
	var st := _state()
	return st.route if st else null


# ---------------------------------------------------------------------------
# Abrir, fechar, abas, salvar, testar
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
	var hud := get_node_or_null(hud_path)
	if hud:
		_hud_was_visible = hud.visible
		hud.visible = false
	if _player():
		_player().set_hold(true)
	if moment_index >= data.moments.size():
		moment_index = data.moments.size() - 1
	if moment_index < 0 and not data.moments.is_empty():
		moment_index = 0
	if data.moments.is_empty():
		tab = Tab.WHEN
	_refresh_all()
	select_tab(tab)
	set_process(true)


func close() -> void:
	if not is_open:
		return
	is_open = false
	_dragging = false
	_text.release_focus()
	_root.visible = false
	set_process(false)
	var hud := get_node_or_null(hud_path)
	if hud:
		hud.visible = _hud_was_visible
	_director().set_data(data)   # o jogo já usa o que foi editado
	if _player():
		_player().set_hold(false)


func select_tab(t: int) -> void:
	tab = t
	for i in _tab_buttons.size():
		_tab_buttons[i].set_pressed_no_signal(i == t)
	_when_page.visible = t == Tab.WHEN
	_char_page.visible = t == Tab.CHARACTERS
	var lines := t == Tab.LINES
	_lines_bar.visible = lines
	_view.visible = lines and not _line().is_empty()
	_overlay.visible = lines
	_text.visible = lines and not _line().is_empty()
	_backdrop.color = BACKDROP if not lines else Color(0, 0, 0, 0)
	_text.release_focus()
	_dragging = false
	if t == Tab.WHEN:
		_refresh_when()
	elif t == Tab.CHARACTERS:
		_refresh_characters(_selected_char())
	else:
		_refresh_moment_option()
		_refresh_line()
	_layout()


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


## Toca a conversa selecionada como o jogador veria; o editor volta no fim.
func test_moment() -> void:
	var m := _moment()
	if m.is_empty() or _player() == null:
		_set_status("Escolha uma conversa primeiro (aba 1. Quando)", true)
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
		if _confirm.visible or _station_menu.visible:
			return   # ESC fecha a janelinha, não o editor
		close()
		get_viewport().set_input_as_handled()   # não abre o menu de opções
	elif is_open and key.keycode == KEY_S and key.ctrl_pressed:
		save()
		get_viewport().set_input_as_handled()


## O trem continua andando: o "trem aqui" do mapa acompanha (4 vezes por segundo).
func _process(delta: float) -> void:
	if tab != Tab.WHEN:
		return
	_map_timer += delta
	if _map_timer >= 0.25:
		_map_timer = 0.0
		_update_map_train()


func _ask(text: String, action: Callable) -> void:
	_confirm_action = action
	_confirm.dialog_text = text
	_confirm.popup_centered()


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
# Conversas (aba Quando)
# ---------------------------------------------------------------------------

## Conversa nova (sem gatilho: chegada na próxima estação).
func add_moment(trigger: Dictionary = {}) -> void:
	if trigger.is_empty():
		var r := _route()
		var station := clampi(r.reached_count, 0, r.station_count() - 1) if r else 0
		trigger = {"type": "arrive", "station": station}
	data.moments.append({"id": StoryData.new_id(), "trigger": trigger,
		"lines": [{"speaker": "", "text": "", "portraits": []}]})
	moment_index = data.moments.size() - 1
	line_index = 0
	portrait_index = -1
	_changed()
	_refresh_all()
	_set_status("Conversa %d criada: escreva as falas na aba 3" % data.moments.size(), true)


func add_station_moment(station: int, type: String) -> void:
	if type == "start":
		add_moment({"type": "start"})
	else:
		add_moment({"type": type, "station": station})


## Conversa nova exatamente onde o trem está agora.
func add_moment_at_train() -> void:
	var st := _state()
	if st == null:
		return
	if st.route.is_complete():
		_set_status("A rota acabou: não há trecho à frente", true)
		return
	var pct := clampf(snappedf(st.route.progress(st.train.distance_m) * 100.0, 0.1), StoryData.MIN_PERCENT, 100.0)
	add_moment({"type": "point", "station": st.route.reached_count, "percent": pct})


func set_trigger(trigger: Dictionary) -> void:
	if _moment().is_empty():
		return
	_moment()["trigger"] = trigger
	_changed()
	_refresh_when()


func delete_moment() -> void:
	if _moment().is_empty():
		return
	data.moments.remove_at(moment_index)
	moment_index = mini(moment_index, data.moments.size() - 1)
	line_index = 0
	portrait_index = -1
	_changed()
	_refresh_all()


func _ask_delete_moment() -> void:
	if _moment().is_empty():
		return
	_ask("Apagar a conversa %d e todas as falas dela?" % (moment_index + 1), delete_moment)


func select_moment(i: int) -> void:
	moment_index = i
	line_index = 0
	portrait_index = -1
	_refresh_when()


func _on_track_clicked(station: int, percent: float) -> void:
	add_moment({"type": "point", "station": station, "percent": percent})


func _on_station_clicked(index: int) -> void:
	_menu_station = index
	_station_menu.clear()
	if index < 0:
		_station_menu.add_item("Conversa no começo de um jogo novo", 0)
	else:
		var n := _route().station_name(index)
		_station_menu.add_item("Conversa quando o trem chegar em %s" % n, 1)
		_station_menu.add_item("Conversa quando o trem sair de %s" % n, 2)
	_station_menu.reset_size()
	_station_menu.popup(Rect2i(Vector2i(_root.get_local_mouse_position()), Vector2i.ZERO))


func _on_station_menu(id: int) -> void:
	add_station_moment(_menu_station, ["start", "arrive", "depart"][id])


func _on_marker_dragged(i: int, station: int, percent: float) -> void:
	if i != moment_index:
		select_moment(i)
	var t: Dictionary = _moment()["trigger"]
	if int(t.get("station", -1)) == station and is_equal_approx(float(t.get("percent", -1.0)), percent):
		return
	_moment()["trigger"] = {"type": "point", "station": station, "percent": percent}
	_changed()
	_refresh_when()


func _on_percent_changed(value: float) -> void:
	if _updating or _moment().is_empty() or _moment()["trigger"]["type"] != "point":
		return
	_moment()["trigger"]["percent"] = clampf(value, StoryData.MIN_PERCENT, 100.0)
	_changed()
	_refresh_when()


## Frase completa de quando a conversa aparece.
func describe_long(m: Dictionary) -> String:
	var t: Dictionary = m["trigger"]
	var r := _route()
	var st := int(t.get("station", 0))
	var station_name := r.station_name(st) if r and st < r.station_count() else "?"
	match str(t["type"]):
		"start":
			return "aparece no começo de um jogo novo"
		"arrive":
			return "aparece quando o trem chegar em " + station_name
		"depart":
			return "aparece quando o trem sair de " + station_name
		"point":
			var from := "o início" if st == 0 else (r.station_name(st - 1) if r else "?")
			return "aparece a " + str(snappedf(float(t["percent"]), 0.1)) + "% do caminho entre " + from + " e " + station_name
	return "?"


func _moment_title(i: int) -> String:
	var m: Dictionary = data.moments[i]
	var first := ""
	for l in m["lines"]:
		if str(l["text"]).strip_edges() != "":
			first = str(l["text"]).strip_edges()
			break
	if first.length() > 40:
		first = first.substr(0, 40) + "..."
	var lines := (m["lines"] as Array).size()
	var title := "%d. %s  ·  %d %s" % [i + 1, StoryData.describe(m["trigger"], _route()), lines, "fala" if lines == 1 else "falas"]
	return title + ("  ·  \"" + first + "\"" if first != "" else "  ·  (sem texto ainda)")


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


func _on_moment_option(idx: int) -> void:
	if _updating:
		return
	moment_index = idx
	line_index = 0
	portrait_index = -1
	_refresh_line()


# ---------------------------------------------------------------------------
# Retratos
# ---------------------------------------------------------------------------

func add_portrait(character_id: String = "") -> void:
	var ids := _char_ids()
	if character_id == "":
		if ids.is_empty() or _add_char_option.selected < 0:
			_set_status("Crie um personagem primeiro (aba 2. Personagens)", true)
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
		p["scale"] = clampf(snappedf(620.0 / tex.get_height(), 0.01), 0.1, 4.0)   # cabe na tela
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


## Retrato debaixo do mouse (o de cima primeiro), ou -1.
func portrait_at(pos: Vector2) -> int:
	for i in range(_view.portraits.size() - 1, -1, -1):
		if _view.portrait_rect(i).has_point(pos):
			return i
	return -1


func _on_root_input(event: InputEvent) -> void:
	if tab != Tab.LINES:
		return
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
# Personagens e imagens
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
		char_name = _new_char_name.text.strip_edges()
	if char_name == "":
		_set_status("Escreva o nome do personagem antes de criar", true)
		return ""
	var base := slug(char_name)
	var id := base
	var n := 2
	while data.characters.has(id):
		id = "%s_%d" % [base, n]
		n += 1
	data.characters[id] = {"name": char_name, "color": NAME_COLORS[data.characters.size() % NAME_COLORS.size()]}
	_new_char_name.text = ""
	_changed()
	_refresh_characters(id)
	_set_status("%s criado: agora escolha a imagem" % char_name, true)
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


func _ask_delete_character() -> void:
	var id := _selected_char()
	if id == "":
		return
	_ask("Apagar %s? Ele sai de todas as falas (as imagens continuam na pasta)." % data.characters[id]["name"], delete_character)


func open_character_folder() -> void:
	var id := _selected_char()
	if id == "":
		return
	var dir := ProjectSettings.globalize_path(StoryAssets.characters_dir.path_join(id))
	DirAccess.make_dir_recursive_absolute(dir)
	OS.shell_open(dir)


## Expressões com imagem na pasta do personagem (sem a "normal" automática).
static func images_of(character_id: String) -> Array:
	var list := []
	var dir := StoryAssets.characters_dir.path_join(character_id)
	if DirAccess.dir_exists_absolute(dir):
		for f in DirAccess.get_files_at(dir):
			if f.get_extension().to_lower() == "png":
				list.append(f.get_basename())
	list.sort()
	return list


static func expressions_of(character_id: String) -> Array:
	var list := [StoryAssets.DEFAULT_EXPRESSION]
	for e in images_of(character_id):
		if not e in list:
			list.append(e)
	return list


## Copia uma imagem (PNG, JPG ou WEBP) para a pasta do personagem como
## <expressão>.png. Sem nome: "normal" se ainda não tem nenhuma, senão o nome do arquivo.
func import_image(character_id: String, source: String, expression: String = "") -> Error:
	if not data.characters.has(character_id):
		_set_status("Escolha um personagem primeiro", true)
		return ERR_DOES_NOT_EXIST
	if not source.get_extension().to_lower() in IMAGE_TYPES:
		_set_status("Use uma imagem PNG, JPG ou WEBP", true)
		return ERR_FILE_UNRECOGNIZED
	var img := Image.load_from_file(source)
	if img == null or img.is_empty():
		_set_status("Não consegui abrir essa imagem", true)
		return ERR_FILE_CORRUPT
	var had := images_of(character_id)
	var expr := slug(expression) if expression.strip_edges() != "" else ""
	if expr == "":
		expr = StoryAssets.DEFAULT_EXPRESSION if not StoryAssets.DEFAULT_EXPRESSION in had else slug(source.get_file().get_basename())
	var dir := ProjectSettings.globalize_path(StoryAssets.characters_dir.path_join(character_id))
	DirAccess.make_dir_recursive_absolute(dir)
	var err := img.save_png(dir.path_join(expr + ".png"))
	if err != OK:
		_set_status("Erro ao copiar a imagem (%s)" % error_string(err), true)
		return err
	StoryAssets.clear_cache()
	if had.is_empty():
		_fit_silhouettes(character_id, img.get_height())
	_expr_name.text = ""
	_refresh_characters(character_id)
	_refresh_portrait_tools()
	_refresh_preview()
	_set_status("Imagem \"%s\" adicionada" % expr, false)
	return OK


## 1ª imagem do personagem: os retratos que eram silhueta ficam do mesmo tamanho.
func _fit_silhouettes(character_id: String, height: int) -> void:
	if height <= 0:
		return
	var k := SILHOUETTE_H / float(height)
	var changed := false
	for m in data.moments:
		for l in m["lines"]:
			for p in l["portraits"]:
				if p["character"] == character_id:
					p["scale"] = clampf(snappedf(float(p["scale"]) * k, 0.01), 0.1, 4.0)
					changed = true
	if changed:
		_changed()


func remove_image(character_id: String, expression: String) -> void:
	var path := ProjectSettings.globalize_path(StoryAssets.portrait_path(character_id, expression))
	for f in [path, path + ".import"]:
		if FileAccess.file_exists(f):
			OS.move_to_trash(f)
	StoryAssets.clear_cache()
	_refresh_characters(character_id)
	_refresh_preview()
	_set_status("Imagem \"%s\" foi para a Lixeira" % expression, false)


func _choose_image() -> void:
	if _selected_char() == "":
		_set_status("Crie ou escolha um personagem primeiro", true)
		return
	_file_dialog.popup_centered_ratio(0.6)


func _on_file_chosen(path: String) -> void:
	import_image(_selected_char(), path, _expr_name.text)


## Arquivos arrastados do Explorer para a janela do jogo.
func _on_files_dropped(files: PackedStringArray) -> void:
	if not is_open:
		return
	if tab != Tab.CHARACTERS:
		select_tab(Tab.CHARACTERS)
	var id := _selected_char()
	if id == "":
		_set_status("Crie ou escolha um personagem antes de soltar a imagem", true)
		return
	for f in files:
		import_image(id, f, _expr_name.text if files.size() == 1 else "")


func _on_char_selected(_i: int) -> void:
	_refresh_char_detail()


func _on_char_name_changed(text: String) -> void:
	var id := _selected_char()
	if _updating or id == "" or text.strip_edges() == "":
		return
	data.characters[id]["name"] = text.strip_edges()
	_changed()
	_char_list.set_item_text(_char_list.get_selected_items()[0], text.strip_edges())


func _on_char_color_changed(color: Color) -> void:
	var id := _selected_char()
	if _updating or id == "":
		return
	data.characters[id]["color"] = "#" + color.to_html(false)
	_char_list.set_item_custom_fg_color(_char_list.get_selected_items()[0], color)
	_changed()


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


# ---------------------------------------------------------------------------
# Atualizar a tela
# ---------------------------------------------------------------------------

func _refresh_all() -> void:
	_refresh_when()
	_refresh_characters(_selected_char())
	_refresh_moment_option()
	_refresh_line()


func _update_map_train() -> void:
	var st := _state()
	if st == null:
		return
	_map.route = st.route
	_map.train_station = st.route.reached_count
	_map.train_frac = st.route.progress(st.train.distance_m) if not st.route.is_complete() else 0.0
	_map.story_distance = st.story_distance
	_map.queue_redraw()


func _refresh_when() -> void:
	_map.moments = data.moments
	_map.selected = moment_index
	_update_map_train()
	_moment_list.clear()
	for i in data.moments.size():
		_moment_list.add_item(_moment_title(i))
	if moment_index >= 0 and moment_index < data.moments.size():
		_moment_list.select(moment_index)
		_moment_list.ensure_current_is_visible()
	var m := _moment()
	for c in _moment_tools:
		c.visible = not m.is_empty()
	_when_warn.text = ""
	if m.is_empty():
		_when_info.text = "Nenhuma conversa escolhida. Clique na linha acima para criar uma."
		_percent_row.visible = false
		return
	_when_info.text = "Conversa %d: %s" % [moment_index + 1, describe_long(m)]
	var t: Dictionary = m["trigger"]
	_percent_row.visible = t["type"] == "point"
	if t["type"] == "point":
		_updating = true
		_percent.value = float(t["percent"])
		_updating = false
	if m["id"] in (_state().story_seen if _state() else []):
		_when_warn.text = "Esta conversa já apareceu nesta partida. Para ver de novo, use Testar conversa."
	elif _map._passed(m):
		_when_warn.text = "Nesta partida o trem já passou daqui. Ela aparece num jogo novo; para ver agora, use Testar conversa."


func _refresh_characters(select_id: String) -> void:
	var ids := _char_ids()
	_char_list.clear()
	for id in ids:
		var i := _char_list.add_item(str(data.characters[id]["name"]))
		_char_list.set_item_custom_fg_color(i, StoryAssets.parse_color(data.characters[id].get("color", ""), DialogueView.DEFAULT_NAME_COLOR))
		var imgs := images_of(id)
		if not imgs.is_empty():
			var e: String = StoryAssets.DEFAULT_EXPRESSION if StoryAssets.DEFAULT_EXPRESSION in imgs else imgs[0]
			_char_list.set_item_icon(i, StoryAssets.portrait_texture(id, e))
	var k := ids.find(select_id)
	if k < 0 and not ids.is_empty():
		k = 0
	if k >= 0:
		_char_list.select(k)
	_refresh_char_detail()
	var keep := _add_char_option.selected
	_add_char_option.clear()
	for id in ids:
		_add_char_option.add_item(str(data.characters[id]["name"]))
	if not ids.is_empty():
		_add_char_option.select(clampi(keep, 0, ids.size() - 1))


func _refresh_char_detail() -> void:
	var id := _selected_char()
	_char_detail.visible = id != ""
	_char_empty.visible = id == ""
	for c in _expr_flow.get_children():
		c.queue_free()
	if id == "":
		return
	_updating = true
	var c: Dictionary = data.characters[id]
	_char_name.text = str(c["name"])
	_char_color.color = StoryAssets.parse_color(c.get("color", ""), DialogueView.DEFAULT_NAME_COLOR)
	_updating = false
	var imgs := images_of(id)
	if imgs.is_empty():
		var l := _label("Ainda sem imagem: na fala aparece uma silhueta no lugar.", 13, HudSkin.CREAM_DARK)
		_expr_flow.add_child(l)
	for e in imgs:
		_expr_flow.add_child(_expr_card(id, e))
	_expr_name.placeholder_text = StoryAssets.DEFAULT_EXPRESSION if imgs.is_empty() else "ex.: feliz, triste, bravo"
	_layout.call_deferred()   # as miniaturas mudam o tamanho mínimo da página


func _expr_card(id: String, expr: String) -> Control:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", HudSkin.box(Color(0.1, 0.11, 0.14), Color(HudSkin.BRASS, 0.5), 1, 6, 6.0))
	var v := VBoxContainer.new()
	card.add_child(v)
	var pic := TextureRect.new()
	pic.custom_minimum_size = Vector2(120, 150)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.texture = StoryAssets.portrait_texture(id, expr)
	v.add_child(pic)
	var name_label := _label(expr, 13)
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(name_label)
	v.add_child(_button("Remover", func(): _ask("Mandar a imagem \"%s\" para a Lixeira?" % expr, remove_image.bind(id, expr))))
	return card


func _refresh_moment_option() -> void:
	_updating = true
	_moment_option.clear()
	for i in data.moments.size():
		_moment_option.add_item(_moment_title(i))
	if moment_index >= 0:
		_moment_option.select(moment_index)
	_updating = false


func _refresh_line() -> void:
	var lines := _lines()
	var has := not lines.is_empty()
	for c in _line_tools:
		c.visible = has
	_moment_option.visible = has
	_text.visible = has and tab == Tab.LINES
	_line_label.text = "Fala %d de %d" % [line_index + 1, lines.size()] if has else "Nenhuma conversa ainda: crie uma na aba 1. Quando"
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
	if l.is_empty() or tab != Tab.LINES:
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
	_header.position = Vector2(8, 8)
	_header.size = Vector2(s.x - 16, 0)
	var top := 8.0 + _header.get_combined_minimum_size().y + 8.0
	for page in [_when_page, _char_page]:
		page.position = Vector2(8, top)
		page.size = Vector2(s.x - 16, s.y - top - 8)
	_lines_bar.position = Vector2(8, top)
	_lines_bar.size = Vector2(s.x - 16, 0)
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

	_backdrop = ColorRect.new()
	_backdrop.name = "Backdrop"
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.color = BACKDROP
	_root.add_child(_backdrop)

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

	_build_header()
	_build_when()
	_build_characters()
	_build_lines_bar()

	_confirm = ConfirmationDialog.new()
	_confirm.name = "Confirm"
	_confirm.title = "Confirmar"
	_confirm.ok_button_text = "Apagar"
	_confirm.cancel_button_text = "Cancelar"
	_confirm.confirmed.connect(func():
		if _confirm_action.is_valid():
			_confirm_action.call())
	_root.add_child(_confirm)

	_file_dialog = FileDialog.new()
	_file_dialog.name = "ImageDialog"
	_file_dialog.title = "Escolher imagem do personagem"
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.use_native_dialog = true
	_file_dialog.filters = PackedStringArray(["*.png, *.jpg, *.jpeg, *.webp ; Imagens"])
	_file_dialog.file_selected.connect(_on_file_chosen)
	_root.add_child(_file_dialog)

	_root.resized.connect(_layout)
	_layout.call_deferred()


func _panel(parent: Control = null) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", HudSkin.box(PANEL_BG, Color(HudSkin.BRASS, 0.8), 2, 8, 10.0))
	(parent if parent else _root).add_child(p)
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


func _spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return c


func _build_header() -> void:
	_header = _panel()
	_header.name = "Header"
	var items: Array = [_label("EDITOR DE HISTÓRIA", 17, HudSkin.BRASS)]
	for i in TAB_NAMES.size():
		var b := _button(TAB_NAMES[i], select_tab.bind(i))
		b.name = "Tab%d" % i
		b.toggle_mode = true
		b.add_theme_font_size_override("font_size", 16)
		b.custom_minimum_size = Vector2(150, 0)
		_tab_buttons.append(b)
		items.append(b)
	_status = _label("", 13)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	items.append_array([_status, _button("Testar conversa", test_moment),
		_button("Salvar (Ctrl+S)", func(): save()), _button("Fechar (F2)", close)])
	_row(_header, items)


func _build_when() -> void:
	_when_page = _panel()
	_when_page.name = "WhenPage"
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	_when_page.add_child(v)
	v.add_child(_label("Clique na linha onde a conversa deve aparecer. Arraste o número para mudar de lugar. Clique numa estação para uma conversa na chegada ou na saída.", 14, HudSkin.CREAM_DARK))
	_map = RouteMap.new()
	_map.name = "RouteMap"
	_map.track_clicked.connect(_on_track_clicked)
	_map.station_clicked.connect(_on_station_clicked)
	_map.marker_pressed.connect(select_moment)
	_map.marker_dragged.connect(_on_marker_dragged)
	v.add_child(_map)

	_when_info = _label("", 18, HudSkin.BRASS)
	_when_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_when_info)
	_when_warn = _label("", 13, Color(1.0, 0.62, 0.3))
	v.add_child(_when_warn)
	_percent = SpinBox.new()
	_percent.name = "Percent"
	_percent.min_value = StoryData.MIN_PERCENT
	_percent.max_value = 100.0
	_percent.step = 0.1
	_percent.suffix = "%"
	_percent.value_changed.connect(_on_percent_changed)
	var write := _button("Escrever as falas  →", select_tab.bind(Tab.LINES))
	var test := _button("Testar conversa", test_moment)
	var del := _button("Apagar conversa", _ask_delete_moment)
	var tools := _row(v, [write, test, del, _spacer()])
	_percent_row = _row(tools, [_label("Ajuste fino do ponto:"), _percent])
	_moment_tools.append_array([write, test, del])

	v.add_child(HSeparator.new())
	_row(v, [_label("Todas as conversas", 13, HudSkin.CREAM_DARK), _spacer(),
		_button("Nova conversa onde o trem está agora", add_moment_at_train)])
	_moment_list = ItemList.new()
	_moment_list.name = "MomentList"
	_moment_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_moment_list.add_theme_font_size_override("font_size", 14)
	_moment_list.item_selected.connect(select_moment)
	_moment_list.item_activated.connect(func(_i): select_tab(Tab.LINES))
	v.add_child(_moment_list)

	_station_menu = PopupMenu.new()
	_station_menu.name = "StationMenu"
	_station_menu.add_theme_font_size_override("font_size", 15)
	_station_menu.id_pressed.connect(_on_station_menu)
	_root.add_child(_station_menu)


func _build_characters() -> void:
	_char_page = _panel()
	_char_page.name = "CharPage"
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	_char_page.add_child(h)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(280, 0)
	left.add_theme_constant_override("separation", 6)
	h.add_child(left)
	left.add_child(_label("Personagens", 16, HudSkin.BRASS))
	_char_list = ItemList.new()
	_char_list.name = "CharList"
	_char_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_char_list.fixed_icon_size = Vector2i(36, 48)
	_char_list.add_theme_font_size_override("font_size", 16)
	_char_list.item_selected.connect(_on_char_selected)
	left.add_child(_char_list)
	left.add_child(_label("Novo personagem:", 13, HudSkin.CREAM_DARK))
	_new_char_name = LineEdit.new()
	_new_char_name.name = "NewCharName"
	_new_char_name.placeholder_text = "Nome"
	_new_char_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_new_char_name.add_theme_font_size_override("font_size", FONT)
	_new_char_name.text_submitted.connect(func(_t): add_character())
	_row(left, [_new_char_name, _button("Criar", func(): add_character())])

	h.add_child(VSeparator.new())
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(right)
	_char_empty = _label("Crie um personagem: escreva o nome à esquerda e clique em Criar.", 16, HudSkin.CREAM_DARK)
	right.add_child(_char_empty)
	_char_detail = VBoxContainer.new()
	_char_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_char_detail.add_theme_constant_override("separation", 10)
	right.add_child(_char_detail)

	_char_name = LineEdit.new()
	_char_name.name = "CharName"
	_char_name.custom_minimum_size = Vector2(260, 0)
	_char_name.add_theme_font_size_override("font_size", 16)
	_char_name.text_changed.connect(_on_char_name_changed)
	_char_color = ColorPickerButton.new()
	_char_color.name = "CharColor"
	_char_color.edit_alpha = false
	_char_color.custom_minimum_size = Vector2(48, 32)
	_char_color.color_changed.connect(_on_char_color_changed)
	_row(_char_detail, [_label("Nome:"), _char_name, _label("Cor do nome:"), _char_color, _spacer(),
		_button("Apagar personagem", _ask_delete_character)])

	_char_detail.add_child(_label("Imagens (expressões)", 16, HudSkin.BRASS))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_char_detail.add_child(scroll)
	_expr_flow = HFlowContainer.new()
	_expr_flow.name = "Images"
	_expr_flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_expr_flow.add_theme_constant_override("h_separation", 10)
	_expr_flow.add_theme_constant_override("v_separation", 10)
	scroll.add_child(_expr_flow)

	_expr_name = LineEdit.new()
	_expr_name.name = "ExprName"
	_expr_name.custom_minimum_size = Vector2(200, 0)
	_expr_name.add_theme_font_size_override("font_size", FONT)
	var choose := _button("Escolher imagem...", _choose_image)
	choose.add_theme_font_size_override("font_size", 16)
	_row(_char_detail, [_label("Nome da expressão:"), _expr_name, choose, _button("Abrir pasta", open_character_folder)])
	_char_detail.add_child(_label("Ou arraste o arquivo de imagem do Explorer para dentro desta janela.
PNG com fundo transparente fica melhor. A imagem é copiada para a pasta do projeto.", 13, HudSkin.CREAM_DARK))


func _build_lines_bar() -> void:
	_lines_bar = _panel()
	_lines_bar.name = "LinesBar"
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_lines_bar.add_child(v)
	_moment_option = _option()
	_moment_option.name = "MomentOption"
	_moment_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_moment_option.item_selected.connect(_on_moment_option)
	_row(v, [_label("Conversa:"), _moment_option])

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
	var hint := _label("Arraste os retratos · roda do mouse muda o tamanho", 12, HudSkin.CREAM_DARK)
	_row(v, [add_label, _add_char_option, add_btn, rm, flip, expr_label, _expr_option, _spacer(), hint])
	_line_tools.append_array([add_label, _add_char_option, add_btn])
	_portrait_tools.append_array([rm, flip, expr_label, _expr_option])
