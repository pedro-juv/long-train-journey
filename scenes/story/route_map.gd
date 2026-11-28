class_name RouteMap
extends Control
## Mapa da viagem do editor de história: uma linha com todas as estações e um
## marcador para cada conversa. Os trechos aparecem com o mesmo tamanho (a
## conversa fica em "X% do caminho até a estação", não em metros).
##
## - Clique na linha: conversa nova naquele ponto (track_clicked).
## - Clique numa estação (ou no "Início"): station_clicked (chegada/partida).
## - Clique num marcador: seleciona; arrastar move as conversas de ponto do trecho.

signal track_clicked(station: int, percent: float)
signal station_clicked(index: int)   # -1 = início do jogo
signal marker_pressed(index: int)
signal marker_dragged(index: int, station: int, percent: float)

const MARGIN_X := 56.0
const TRACK_Y := 112.0
const MARKER_R := 12.0
const STACK := 26.0
const STATION_R := 9.0
const HIT_TRACK := 44.0

## Lista de momentos (a mesma do StoryData; só leitura aqui).
var moments: Array = []
var route: StationTracker
var selected: int = -1
## Onde o trem está: trecho (estação de destino) e fração de 0 a 1.
var train_station: int = 0
var train_frac: float = 0.0
## Até onde a história já foi conferida nesta partida (m).
var story_distance: float = 0.0

var _drag: int = -1
var _hover := Vector2(-1, -1)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(0, 200)
	mouse_exited.connect(func():
		_hover = Vector2(-1, -1)
		queue_redraw())


func _count() -> int:
	return route.station_count() if route else 0


func _seg_w() -> float:
	return (size.x - MARGIN_X * 2.0) / maxf(1.0, float(_count()))


## x de um ponto: trecho `station` (destino) e fração 0..1 dentro dele.
func x_of(station: int, frac: float) -> float:
	return MARGIN_X + (float(station) + frac) * _seg_w()


## x da estação i (-1 = início da linha).
func station_x(i: int) -> float:
	return MARGIN_X + float(i + 1) * _seg_w()


## Ponto do trecho debaixo de x: [estação, porcentagem].
func point_at_x(x: float) -> Array:
	var n := _count()
	var u := clampf((x - MARGIN_X) / _seg_w(), 0.0, float(n))
	var st := clampi(int(floor(u)), 0, n - 1)
	var pct := clampf(snappedf((u - float(st)) * 100.0, 0.5), StoryData.MIN_PERCENT, 100.0)
	return [st, pct]


## Posição de cada marcador (mesma ordem de `moments`).
func marker_positions() -> Array[Vector2]:
	var out: Array[Vector2] = []
	var used: Array[Vector2] = []
	for m in moments:
		var t: Dictionary = m["trigger"]
		var x := MARGIN_X
		match str(t["type"]):
			"point":
				x = x_of(int(t["station"]), float(t["percent"]) / 100.0)
			"arrive":
				x = station_x(int(t["station"])) - 10.0
			"depart":
				x = station_x(int(t["station"])) + 10.0
		var p := Vector2(x, TRACK_Y - 34.0)
		for u in used:   # empilha os que caem no mesmo lugar
			if absf(u.x - p.x) < MARKER_R * 1.6 and absf(u.y - p.y) < 1.0:
				p.y -= STACK
		used.append(p)
		out.append(p)
	return out


func marker_at(pos: Vector2) -> int:
	var ps := marker_positions()
	for i in range(ps.size() - 1, -1, -1):
		if ps[i].distance_to(pos) <= MARKER_R + 3.0:
			return i
	return -1


## Estação debaixo do mouse (bolinha ou nome), -1 = início, -2 = nenhuma.
func station_at(pos: Vector2) -> int:
	for i in range(-1, _count()):
		var x := station_x(i)
		if Vector2(x, TRACK_Y).distance_to(pos) <= STATION_R + 6.0:
			return i
		if absf(pos.x - x) < minf(_seg_w() * 0.45, 60.0) and pos.y > TRACK_Y + 14.0 and pos.y < TRACK_Y + 60.0:
			return i
	return -2


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb and mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			var k := marker_at(mb.position)
			if k >= 0:
				marker_pressed.emit(k)
				_drag = k if str(moments[k]["trigger"]["type"]) == "point" else -1
			else:
				var s := station_at(mb.position)
				if s >= -1:
					station_clicked.emit(s)
				elif absf(mb.position.y - TRACK_Y) <= HIT_TRACK and mb.position.x >= MARGIN_X and mb.position.x <= size.x - MARGIN_X:
					var p := point_at_x(mb.position.x)
					track_clicked.emit(p[0], p[1])
		else:
			_drag = -1
		accept_event()
		return
	var mm := event as InputEventMouseMotion
	if mm:
		_hover = mm.position
		if _drag >= 0 and _drag < moments.size():
			var p := point_at_x(mm.position.x)
			marker_dragged.emit(_drag, p[0], p[1])
		queue_redraw()
		accept_event()


func _passed(m: Dictionary) -> bool:
	var t: Dictionary = m["trigger"]
	if route == null:
		return false
	match str(t["type"]):
		"start":
			return route.reached_count > 0
		"arrive":
			return route.is_reached(int(t["station"]))
		"depart":
			return route.reached_count > int(t["station"]) + 1
		"point":
			return StoryData.point_distance(t, route) <= story_distance
	return false


func _draw() -> void:
	var font := get_theme_default_font()
	var n := _count()
	if n == 0:
		return
	var x0 := station_x(-1)
	var x1 := station_x(n - 1)
	var tx := x_of(train_station, train_frac) if train_station < n else x1
	# linha: já percorrida em latão, à frente em cinza
	draw_line(Vector2(x0, TRACK_Y), Vector2(x1, TRACK_Y), Color(HudSkin.METAL, 0.45), 4.0)
	draw_line(Vector2(x0, TRACK_Y), Vector2(tx, TRACK_Y), Color(HudSkin.BRASS, 0.85), 4.0)
	# onde o mouse está: prévia do ponto
	if _drag < 0 and _hover.x >= x0 and _hover.x <= x1 and absf(_hover.y - TRACK_Y) <= HIT_TRACK and marker_at(_hover) < 0 and station_at(_hover) < -1:
		var p := point_at_x(_hover.x)
		var hx := x_of(p[0], p[1] / 100.0)
		draw_line(Vector2(hx, TRACK_Y - 18), Vector2(hx, TRACK_Y + 18), Color(HudSkin.CREAM, 0.6), 2.0)
		draw_string(font, Vector2(hx - 60, TRACK_Y - 24), str(p[1]) + "%  ·  clique para criar", HORIZONTAL_ALIGNMENT_CENTER, 120, 12, HudSkin.CREAM)
	# início e estações
	_draw_station(font, -1, "Início do jogo", x0)
	for i in n:
		_draw_station(font, i, route.station_name(i), station_x(i))
	# trem
	draw_rect(Rect2(tx - 9, TRACK_Y + 8, 18, 9), HudSkin.BRASS)
	draw_string(font, Vector2(tx - 40, TRACK_Y + 70), "trem aqui", HORIZONTAL_ALIGNMENT_CENTER, 80, 12, HudSkin.BRASS)
	# marcadores das conversas
	var ps := marker_positions()
	for i in ps.size():
		var m: Dictionary = moments[i]
		var p := ps[i]
		var base_y := TRACK_Y - (STATION_R if str(m["trigger"]["type"]) != "point" else 2.0)
		if absf(p.y - (TRACK_Y - 34.0)) < 1.0:
			draw_line(Vector2(p.x, p.y + MARKER_R), Vector2(p.x, base_y), Color(HudSkin.BRASS, 0.8), 2.0)
		var col := Color(0.89, 0.63, 0.23) if not _passed(m) else Color(0.5, 0.48, 0.44)
		var r := MARKER_R + (3.0 if i == selected else 0.0)
		draw_circle(p, r, col)
		if i == selected:
			draw_arc(p, r + 3.0, 0, TAU, 32, HudSkin.CREAM, 2.0)
		draw_string(font, p + Vector2(-12, 5), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, 24, 13, HudSkin.INK)


func _draw_station(font: Font, i: int, label: String, x: float) -> void:
	var reached := i < 0 or (route and route.is_reached(i))
	var hover := station_at(_hover) == i and marker_at(_hover) < 0
	var fill := HudSkin.BRASS if reached else HudSkin.WOOD_LIGHT
	draw_circle(Vector2(x, TRACK_Y), STATION_R + (2.0 if hover else 0.0), fill)
	draw_arc(Vector2(x, TRACK_Y), STATION_R + (2.0 if hover else 0.0), 0, TAU, 24, HudSkin.CREAM if hover else HudSkin.INK, 2.0)
	var w := minf(_seg_w() - 6.0, 120.0)
	draw_multiline_string(font, Vector2(x - w / 2.0, TRACK_Y + 30), label, HORIZONTAL_ALIGNMENT_CENTER, w, 12, 2, HudSkin.CREAM if hover else HudSkin.CREAM_DARK)
