class_name StoryDirector
extends Node
## Decide QUANDO cada momento da história toca (story/story.json) e manda
## para o StoryPlayer. Cada momento toca uma vez só por partida: os vistos
## ficam no save (GameState.story_seen).
##
## - Início do jogo: partida nova (nenhuma estação alcançada ainda).
## - Chegada: quando o trem alcança a estação.
## - Partida: quando o trem sai da estação (clique em Partir ou sozinho). Com
##   "Parar nas estações" desligado o trem passa direto: toca logo depois da chegada.
## - Ponto do trecho: quando a distância passa do ponto, inclusive com o jogo
##   fechado (aparece ao voltar). Pontos criados atrás de onde o trem já está
##   não tocam (GameState.story_distance guarda até onde já foi conferido).

@export var game_path: NodePath = NodePath("../Game")
@export var player_path: NodePath = NodePath("../StoryPlayer")
@export var story_path: String = StoryData.DEFAULT_PATH

var data: StoryData

var _next_point: float = INF
var _loaded := false   # antes do 1º game_loaded a distância ainda não é a do save


func _ready() -> void:
	data = StoryData.load_file(story_path)
	EventBus.game_loaded.connect(_on_game_loaded)
	EventBus.station_reached.connect(_on_station_reached)
	EventBus.station_departed.connect(_on_station_departed)
	EventBus.distance_changed.connect(_on_distance_changed)


## Troca a história em uso (o editor chama depois de mexer).
func set_data(new_data: StoryData) -> void:
	data = new_data
	_refresh_next_point()


func _state() -> GameState:
	var game := get_node_or_null(game_path)
	return game.state if game else null


func _player() -> StoryPlayer:
	return get_node_or_null(player_path) as StoryPlayer


func _play(moment: Dictionary) -> void:
	var st := _state()
	if st == null or moment["id"] in st.story_seen:
		return
	st.story_seen.append(moment["id"])
	var player := _player()
	if player:
		player.play(moment, data.characters)


func _on_game_loaded() -> void:
	_loaded = true
	var st := _state()
	if st == null:
		return
	if st.route.reached_count == 0:
		for m in data.moments_for("start", -1, st.story_seen):
			_play(m)
	_check_points(st.train.distance_m)   # pontos passados com o jogo fechado


func _on_station_reached(index: int, _station_name: String) -> void:
	var st := _state()
	if st == null:
		return
	for m in data.moments_for("arrive", index, st.story_seen):
		_play(m)
	var stops := st.stop_at_stations or index == 0
	if not stops:
		_play_departure(index)


func _on_station_departed() -> void:
	var st := _state()
	if st:
		_play_departure(st.route.reached_count - 1)


func _play_departure(index: int) -> void:
	if index < 0:
		return
	for m in data.moments_for("depart", index, _state().story_seen):
		_play(m)


## Chamado a cada quadro com o trem andando: só compara com o próximo ponto.
func _on_distance_changed(distance_m: float) -> void:
	if not _loaded:
		return
	if distance_m >= _next_point:
		_check_points(distance_m)
	else:
		var st := _state()
		if st:
			st.story_distance = distance_m


func _check_points(distance_m: float) -> void:
	var st := _state()
	if st == null:
		return
	for m in data.points_between(st.route, st.story_distance, distance_m, st.story_seen):
		_play(m)
	st.story_distance = distance_m
	_refresh_next_point()


func _refresh_next_point() -> void:
	var st := _state()
	_next_point = data.next_point_after(st.route, st.story_distance, st.story_seen) if st else INF
