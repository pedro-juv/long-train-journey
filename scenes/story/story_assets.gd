class_name StoryAssets
extends RefCounted
## Imagens dos personagens da história: story/characters/<personagem>/<expressão>.png
## (de preferência PNG com fundo transparente). Sem imagem, a caixa de fala
## desenha uma silhueta provisória no lugar.

const CHARACTERS_DIR := "res://story/characters"
const DEFAULT_EXPRESSION := "normal"

static var _cache := {}


static func portrait_path(character_id: String, expression: String) -> String:
	var expr := expression if expression != "" else DEFAULT_EXPRESSION
	return CHARACTERS_DIR.path_join(character_id).path_join(expr + ".png")


## Textura do retrato, ou null se a imagem ainda não existe.
static func portrait_texture(character_id: String, expression: String) -> Texture2D:
	if character_id == "":
		return null
	var path := portrait_path(character_id, expression)
	if _cache.has(path):
		return _cache[path]
	var tex: Texture2D = null
	if ResourceLoader.exists(path):
		tex = load(path) as Texture2D
	elif FileAccess.file_exists(path):   # imagem nova, o Godot ainda não importou
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img != null and not img.is_empty():
			tex = ImageTexture.create_from_image(img)
	_cache[path] = tex
	return tex


## Esquece as imagens já lidas (o editor chama depois de você trocar um PNG).
static func clear_cache() -> void:
	_cache.clear()


static func parse_color(value, fallback: Color) -> Color:
	var s := str(value)
	if s == "" or not Color.html_is_valid(s):
		return fallback
	return Color.html(s)
