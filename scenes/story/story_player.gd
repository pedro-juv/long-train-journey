class_name StoryPlayer
extends CanvasLayer
## Toca as conversas da história na caixa de fala (DialogueView).
## O jogo NÃO pausa: o trem continua andando e o carvão entrando. Enquanto a
## conversa está aberta, clique, Espaço (ou o atalho da caldeira) e Enter
## avançam a fala em vez de atiçar a caldeira. ESC continua abrindo o menu.
## Com o trem flutuante ou as notas da versão na frente, a conversa espera.
##
## Um momento é {"id": "...", "lines": [falas]} (ver DialogueView).

@export var float_path: NodePath = NodePath("../FloatMode")
@export var notes_path: NodePath = NodePath("../PatchNotes")

var is_playing: bool = false
## Segura as conversas (editor de história aberto).
var hold: bool = false
var moment_id: String = ""
var line_index: int = 0

var _view: DialogueView
var _lines: Array = []
var _characters: Dictionary = {}
var _queue: Array = []   # [momento, personagens] esperando a vez


func _ready() -> void:
	layer = 16   # acima da HUD, abaixo do menu de opções (20)
	_view = DialogueView.new()
	_view.name = "Dialogue"
	_view.visible = false
	add_child(_view)
	_view.advance_requested.connect(advance)
	_view.skip_requested.connect(finish)
	var float_mode := get_node_or_null(float_path)
	if float_mode:
		float_mode.changed.connect(_on_float_changed)
	set_process(false)


func view() -> DialogueView:
	return _view


## Põe uma conversa na fila e começa assim que puder.
func play(moment: Dictionary, characters: Dictionary) -> void:
	if (moment.get("lines", []) as Array).is_empty():
		return
	_queue.append([moment, characters])
	_try_start()


## Próxima fala (o primeiro toque só completa a frase que está aparecendo).
func advance() -> void:
	if not is_playing:
		return
	if _view.is_revealing():
		_view.complete()
		return
	line_index += 1
	if line_index >= _lines.size():
		finish()
	else:
		_view.show_line(_lines[line_index], _characters)


## Encerra a conversa (fim ou "Pular").
func finish() -> void:
	if not is_playing:
		return
	is_playing = false
	_view.visible = false
	var id := moment_id
	moment_id = ""
	EventBus.story_finished.emit(id)
	_try_start()


## Editor aberto: esconde a conversa e não começa outra até soltar.
func set_hold(on: bool) -> void:
	hold = on
	if is_playing:
		var float_mode := get_node_or_null(float_path)
		_view.visible = not on and not (float_mode and float_mode.active)
	if not on:
		_try_start()


func _can_show() -> bool:
	if hold:
		return false
	var float_mode := get_node_or_null(float_path)
	if float_mode and float_mode.active:
		return false
	var notes := get_node_or_null(notes_path)
	return not (notes and notes.is_open)


func _try_start() -> void:
	if is_playing or _queue.is_empty():
		set_process(false)
		return
	if not _can_show():
		set_process(true)   # tenta de novo nos próximos quadros
		return
	set_process(false)
	var next: Array = _queue.pop_front()
	var moment: Dictionary = next[0]
	_characters = next[1]
	_lines = moment.get("lines", [])
	moment_id = str(moment.get("id", ""))
	line_index = 0
	is_playing = true
	_view.visible = true
	_view.show_line(_lines[0], _characters)
	EventBus.story_started.emit(moment_id)


## Só roda enquanto há conversa esperando a vez.
func _process(_delta: float) -> void:
	_try_start()


func _on_float_changed(active: bool) -> void:
	if is_playing:
		_view.visible = not active and not hold
	elif not active:
		_try_start()


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if not is_playing or not _view.visible or key == null:
		return
	if event.is_action_pressed("toggle_options"):
		return   # o menu (ESC) abre por cima; a conversa espera
	if not key.pressed or key.echo:
		return
	if key.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER] or Hotkeys.is_stoke_event(event):
		advance()
		get_viewport().set_input_as_handled()


# --- Conversa de exemplo para os testes e capturas (sem personagens definitivos) ---

static func demo_characters() -> Dictionary:
	return {
		"teste_a": {"name": "Personagem A", "color": "#e2a23a"},
		"teste_b": {"name": "Personagem B", "color": "#7fa8d0"},
	}


static func demo_moment() -> Dictionary:
	var both := [
		{"character": "teste_a", "expression": "normal", "x": 330.0, "y": 720.0, "scale": 1.0, "flip": false},
		{"character": "teste_b", "expression": "normal", "x": 950.0, "y": 720.0, "scale": 1.0, "flip": true},
	]
	return {"id": "teste", "lines": [
		{"speaker": "", "text": "Texto de teste do narrador. A caixa é meio transparente e o trem continua andando atrás dela.", "portraits": both},
		{"speaker": "teste_a", "text": "Fala de teste do Personagem A. Clique, Espaço ou Enter para avançar; o primeiro toque completa a frase.", "portraits": both},
		{"speaker": "teste_b", "text": "Fala de teste do Personagem B. Quem não está falando fica mais escuro. No editor (F8) dá para arrastar os retratos.", "portraits": both},
	]}
