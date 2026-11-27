extends Node
## SaveManager — salvamento local.
##
## Grava um dicionário em JSON em user://save.json.
## Não conhece as regras do jogo: o GameState monta e lê o dicionário
## (inclusive o número de versão). Cloud Save pertence a etapas futuras.
##
## A gravação é segura: escreve num arquivo temporário e só então substitui o
## save, para que uma queda no meio da gravação não corrompa o progresso.

const SAVE_PATH := "user://save.json"
const TEMP_PATH := "user://save.json.tmp"

## Arquivos do jogador levados da pasta antiga para a nova (v0.10.0).
const LEGACY_FILES := ["save.json", "settings.cfg"]


## Roda antes da cena principal: as telas e o GameController já encontram
## o progresso na pasta nova.
func _ready() -> void:
	if not OS.has_feature("web"):   # no navegador a pasta não depende do nome
		migrate_legacy_dir(legacy_user_dir(), OS.get_user_data_dir())


## Pasta de dados de antes da v0.10.0, quando o jogo ainda tinha o nome
## antigo e usava a pasta padrão do Godot.
static func legacy_user_dir() -> String:
	var godot_dir := "godot" if OS.get_name() == "Linux" else "Godot"
	return OS.get_data_dir().path_join(godot_dir).path_join("app_userdata").path_join("Idle Train")


## Copia o save e as configurações da pasta antiga para a nova, só se a nova
## ainda não tiver nenhum dos dois (nunca sobrescreve). A pasta antiga fica
## intacta, como cópia de segurança. Retorna quantos arquivos copiou.
static func migrate_legacy_dir(from_dir: String, to_dir: String) -> int:
	if from_dir.simplify_path() == to_dir.simplify_path() or not DirAccess.dir_exists_absolute(from_dir):
		return 0
	for f in LEGACY_FILES:
		if FileAccess.file_exists(to_dir.path_join(f)):
			return 0
	DirAccess.make_dir_recursive_absolute(to_dir)
	var copied := 0
	for f in LEGACY_FILES:
		var src: String = from_dir.path_join(f)
		if FileAccess.file_exists(src) and DirAccess.copy_absolute(src, to_dir.path_join(f)) == OK:
			copied += 1
	if copied > 0:
		print("SaveManager: progresso copiado da pasta antiga (%d arquivo(s))." % copied)
	return copied


func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


func save_game(data: Dictionary) -> bool:
	var file := FileAccess.open(TEMP_PATH, FileAccess.WRITE)
	if file == null:
		push_error("SaveManager: não foi possível abrir %s para escrita (%s)" % [TEMP_PATH, FileAccess.get_open_error()])
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	var err := DirAccess.rename_absolute(ProjectSettings.globalize_path(TEMP_PATH), ProjectSettings.globalize_path(SAVE_PATH))
	if err != OK:
		push_error("SaveManager: falha ao substituir o save (%s)" % err)
		return false
	return true


## Retorna o dicionário salvo, ou um dicionário vazio se não houver save válido.
func load_game() -> Dictionary:
	if not has_save():
		return {}
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		push_error("SaveManager: não foi possível abrir %s para leitura" % SAVE_PATH)
		return {}
	var text := file.get_as_text()
	file.close()
	var parsed = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("SaveManager: save inválido, ignorando.")
		return {}
	return parsed


func delete_save() -> void:
	if has_save():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
