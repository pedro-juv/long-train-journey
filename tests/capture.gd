extends Node
## Captura telas do jogo em alguns temas (comparação visual).
## Rodar: godot --path . res://tests/capture.tscn -- <pasta_de_saida>

## [tema, última estação alcançada]: a região é a do trecho até a próxima estação.
const THEMES := [["inicio", -1], ["tomada", 0], ["deserto", 1], ["ruinas", 2], ["inverno", 3],
	["tunel", 4], ["alagada", 5], ["fossa", 6], ["ceu", 7], ["cinzas", 8]]

var _main: Node


## Guarda o save e as configurações do jogador e devolve no fim (este teste
## apaga o save e as notas da versão marcariam a versão como vista).
const _KEEP := [["user://save.json", "user://save_backup_%s.json"], ["user://settings.cfg", "user://settings_backup_%s.cfg"]]


static func _backup_user_files(tag: String) -> void:
	for pair in _KEEP:
		var src := ProjectSettings.globalize_path(pair[0])
		var dst := ProjectSettings.globalize_path(pair[1] % tag)
		if FileAccess.file_exists(src):
			DirAccess.copy_absolute(src, dst)
	PatchNotes.mark_seen()


static func _restore_user_files(tag: String) -> void:
	for pair in _KEEP:
		var dst := ProjectSettings.globalize_path(pair[0])
		var bak := ProjectSettings.globalize_path(pair[1] % tag)
		if FileAccess.file_exists(bak):
			DirAccess.copy_absolute(bak, dst)
			DirAccess.remove_absolute(bak)
		elif FileAccess.file_exists(dst):
			DirAccess.remove_absolute(dst)


func _ready() -> void:
	var out := "user://capturas"
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	_backup_user_files("capture")
	SaveManager.delete_save()
	_main = load("res://scenes/main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	var game := _main.get_node("Game")
	var view := _main.get_node("TrainView")
	_main.get_node("PatchNotes").close()   # pode abrir sozinha (versão nova)
	for t in THEMES:
		var station: int = t[1]
		if station >= 0:
			game.state.train.distance_m = game.state.route.target_distance(station) + 10.0
			game.state.route.update(game.state.train.distance_m)
		game.state.station_stop_left = 0.0
		game.state.train.current_speed = game.state.cruise_speed()
		view._on_game_loaded()   # entra direto no tema, sem transição
		game.state.click_income_rate = 4910.0 if t[0] == "deserto" else 0.0   # porta com a linha dos cliques
		for i in 90:
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png(out.path_join("%s.png" % t[0]))
		print("capturado: ", t[0])
	# trem flutuante nas regiões novas (fundo preto = desktop)
	for t in [["tunel", 4], ["alagada", 5], ["fossa", 6], ["ceu", 7], ["cinzas", 8]]:
		game.state.route.reached_count = 0
		game.state.train.distance_m = game.state.route.target_distance(t[1]) + 10.0
		game.state.route.update(game.state.train.distance_m)
		view._on_game_loaded()
		view.set_floating(true)
		_main.get_node("HUD").visible = false
		for i in 40:
			await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out.path_join("flutuante_%s.png" % t[0]))
		print("capturado: flutuante_", t[0])
		view.set_floating(false)
		_main.get_node("HUD").visible = true
	# parada na estação: plataforma, placa e lampiões
	view._station_signs.append({"x": view._platform_stop_x(), "name": "Cidade Tomada"})
	view._on_train_state_changed(TrainMovement.State.AT_STATION)
	view._on_speed_changed(0.0, 0.0, 0.0)
	game.set_process(false)
	game.state.train.state = TrainMovement.State.AT_STATION   # placa com o botão Partir
	game.state.waiting_departure = true
	_main.get_node("HUD")._refresh_state_label()
	for i in 40:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(out.path_join("estacao.png"))
	print("capturado: estacao")
	# saindo da estação: a escuridão alcança a tela por um instante
	view._dark_depart = 0.75
	view._dark_surge = 0.6
	for i in 6:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(out.path_join("partida.png"))
	print("capturado: partida")
	game.state.waiting_departure = false
	game.set_process(true)
	# menu de opções aberto (jogo pausado)
	_main.get_node("OptionsMenu").open()
	for i in 60:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(out.path_join("menu.png"))
	print("capturado: menu")
	_main.get_node("PatchNotes").open()
	for i in 30:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(out.path_join("notas.png"))
	print("capturado: notas")
	_main.get_node("PatchNotes").close()
	_main.get_node("OptionsMenu").close()
	# caixa de fala da história (conversa de teste, silhuetas provisórias)
	var story: StoryPlayer = _main.get_node("StoryPlayer")
	story.play(StoryPlayer.demo_moment(), StoryPlayer.demo_characters())
	for i in 20:
		await get_tree().process_frame
	story.view().complete()
	for i in 10:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(out.path_join("fala_narrador.png"))
	story.advance()
	story.view().complete()
	for i in 10:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(out.path_join("fala_personagem.png"))
	print("capturado: fala")
	story.finish()
	# editor de história (F8), só na memória: nada é salvo
	var ed: StoryEditor = _main.get_node("StoryEditor")
	ed.open()
	ed.add_moment()
	var cid := ed.add_character("Personagem A")
	ed._speaker_option.select(1)
	ed._on_speaker_selected(1)
	ed.add_portrait(cid)
	var t: TextEdit = ed.get_node("Root/LineText")
	t.text = "Escrevendo a fala direto na caixa..."
	t.text_changed.emit()
	for i in 20:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(out.path_join("editor.png"))
	print("capturado: editor")
	ed.close()
	remove_child(_main)
	_main.free()   # sem salvar por cima do save devolvido
	_restore_user_files("capture")
	get_tree().quit()
