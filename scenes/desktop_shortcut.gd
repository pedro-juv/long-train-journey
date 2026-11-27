class_name DesktopShortcut
extends CanvasLayer
## Atalho na área de trabalho (só na versão Windows exportada).
##
## Cria "<nome do jogo>.lnk" na área de trabalho do jogador, apontando para o
## executável, com o ícone do trem (vem do próprio .exe). Pode ser criado pelo
## menu de opções (ESC) e, uma única vez, pela pergunta da primeira abertura,
## que espera as notas da versão fecharem. Se o jogador já respondeu, fica
## salvo em user://settings.cfg ("shortcut"/"asked").
##
## Não aparece no navegador nem ao rodar pelo editor do Godot.

const SETTINGS_PATH := "user://settings.cfg"

## Testes: trata o jogo como a versão Windows exportada.
static var force_supported := false

@export var notes_path: NodePath = NodePath("../PatchNotes")
@export var float_path: NodePath = NodePath("../FloatMode")

var is_open: bool = false
var _pending: bool = false

var _root: Control
var _text: Label
var _yes_button: Button
var _no_button: Button


static func supported() -> bool:
	return force_supported or (OS.get_name() == "Windows" and OS.has_feature("template"))


static func link_name() -> String:
	return "%s.lnk" % ProjectSettings.get_setting("application/config/name", "Long Train Journey")


## Caminho do atalho. Usa a pasta da área de trabalho do Windows, mesmo que
## ela esteja no OneDrive.
static func link_path() -> String:
	return OS.get_system_dir(OS.SYSTEM_DIR_DESKTOP).path_join(link_name())


static func exists() -> bool:
	return FileAccess.file_exists(link_path())


static func was_asked() -> bool:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return false
	return bool(cfg.get_value("shortcut", "asked", false))


static func mark_asked() -> void:
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)   # mantém as outras seções
	cfg.set_value("shortcut", "asked", true)
	cfg.save(SETTINGS_PATH)


static func should_ask_on_start() -> bool:
	return supported() and not was_asked() and not exists()


## Comando do PowerShell que grava o atalho (Windows Script Host).
static func build_command(target: String, link: String) -> String:
	var t := _ps_quote(target)
	var dir := _ps_quote(target.get_base_dir())
	var title := _ps_quote(str(ProjectSettings.get_setting("application/config/name", "")))
	return ("$s = New-Object -ComObject WScript.Shell; $l = $s.CreateShortcut(%s); " +
		"$l.TargetPath = %s; $l.WorkingDirectory = %s; $l.IconLocation = %s; " +
		"$l.Description = %s; $l.Save()") % [_ps_quote(link), t, dir, _ps_quote(target + ",0"), title]


## Texto entre aspas simples do PowerShell, com barras do Windows.
static func _ps_quote(s: String) -> String:
	return "'%s'" % s.replace("/", "\\").replace("'", "''")


## Cria (ou recria) o atalho. Retorna true se o arquivo existe no fim.
static func create(target: String = OS.get_executable_path(), link: String = link_path()) -> bool:
	if OS.get_name() != "Windows":
		return false
	var out := []
	OS.execute("powershell.exe", ["-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass",
		"-Command", build_command(target, link)], out, true)
	return FileAccess.file_exists(link)


func _ready() -> void:
	layer = 31   # acima das notas da versão (30)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	_root.visible = false
	_pending = should_ask_on_start()
	set_process(_pending)


## Espera as notas da versão (e a janelinha flutuante) saírem da frente.
func _process(_delta: float) -> void:
	var notes := get_node_or_null(notes_path)
	var float_mode := get_node_or_null(float_path)
	if (notes and notes.is_open) or (float_mode and float_mode.active):
		return
	_pending = false
	set_process(false)
	open()


func open() -> void:
	_text.text = "Criar um atalho do %s na área de trabalho?" % ProjectSettings.get_setting("application/config/name", "")
	_yes_button.visible = true
	_no_button.text = "AGORA NÃO"
	_root.visible = true
	is_open = true


func close() -> void:
	_root.visible = false
	is_open = false


func _on_yes() -> void:
	mark_asked()
	if create():
		close()
		return
	_text.text = "Não foi possível criar o atalho.\nTente de novo pelo menu de opções (ESC)."
	_yes_button.visible = false
	_no_button.text = "FECHAR"


func _on_no() -> void:
	mark_asked()
	close()


func _input(event: InputEvent) -> void:
	if not is_open:
		return
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
		_on_no()
	if key != null or event.is_action_pressed("toggle_options"):
		get_viewport().set_input_as_handled()   # com a pergunta aberta o teclado não age no jogo


func _build() -> void:
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)
	var board := PanelContainer.new()
	board.name = "Board"
	board.custom_minimum_size = Vector2(520, 0)
	var paper := HudSkin.ticket_style()
	paper.set_content_margin_all(22)
	board.add_theme_stylebox_override("panel", paper)
	center.add_child(board)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	board.add_child(vbox)
	var title := Label.new()
	title.text = "ATALHO"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", HudSkin.WINE)
	vbox.add_child(title)
	_text = Label.new()
	_text.name = "Text"
	_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.add_theme_font_size_override("font_size", 18)
	_text.add_theme_color_override("font_color", HudSkin.INK)
	vbox.add_child(_text)
	var hint := Label.new()
	hint.text = "Também dá para criar depois, pelo menu de opções (ESC)."
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", HudSkin.INK)
	vbox.add_child(hint)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	vbox.add_child(row)
	_yes_button = _make_button("YesButton", "CRIAR ATALHO", HudSkin.WINE_LIGHT, HudSkin.WINE)
	_yes_button.pressed.connect(_on_yes)
	row.add_child(_yes_button)
	_no_button = _make_button("NoButton", "AGORA NÃO", HudSkin.CREAM_DARK, HudSkin.BRASS_DARK, HudSkin.INK)
	_no_button.pressed.connect(_on_no)
	row.add_child(_no_button)


func _make_button(node_name: String, text: String, bg: Color, pressed_bg: Color, font: Color = HudSkin.CREAM) -> Button:
	var b := Button.new()
	b.name = node_name
	b.text = text
	b.custom_minimum_size = Vector2(200, 46)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 18)
	for state in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(state, font)
	b.add_theme_stylebox_override("normal", HudSkin.button_style(bg))
	b.add_theme_stylebox_override("hover", HudSkin.button_style(bg.lightened(0.12)))
	b.add_theme_stylebox_override("pressed", HudSkin.button_style(pressed_bg, true))
	return b
