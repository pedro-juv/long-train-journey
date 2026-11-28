class_name StoryData
extends RefCounted
## História do jogo: personagens e momentos de fala (res://story/story.json).
## Só dados: quem decide quando tocar é o StoryDirector, quem mostra é o
## StoryPlayer e quem edita é o editor de história (F2, só pelo projeto).
##
## Formato:
##   {"format": 1,
##    "characters": {"<id>": {"name": "...", "color": "#rrggbb"}},
##    "moments": [{"id": "...", "trigger": {...}, "lines": [falas]}]}
## Gatilhos ("trigger"):
##   {"type": "start"}                                 início de partida nova
##   {"type": "arrive", "station": i}                  chegada na estação i
##   {"type": "depart", "station": i}                  partida da estação i
##   {"type": "point", "station": i, "percent": p}     p% do caminho até a estação i
## Falas: ver DialogueView. Cada momento toca uma vez só por partida.

const FORMAT := 1
const DEFAULT_PATH := "res://story/story.json"
const TRIGGERS := ["start", "arrive", "depart", "point"]
const TRIGGER_NAMES := {
	"start": "Início do jogo",
	"arrive": "Chegada na estação",
	"depart": "Partida da estação",
	"point": "Ponto do trecho",
}
const MIN_PERCENT := 0.5
const MAX_PORTRAITS := 3

var characters: Dictionary = {}
var moments: Array = []


static func load_file(path: String = DEFAULT_PATH) -> StoryData:
	var d := StoryData.new()
	if not FileAccess.file_exists(path):
		return d
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return d
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		d.from_dict(parsed)
	else:
		push_warning("story.json inválido: história vazia")
	return d


## Grava o arquivo (com uma cópia .bak do anterior ao lado).
func save_file(path: String = DEFAULT_PATH) -> Error:
	if FileAccess.file_exists(path):
		DirAccess.copy_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(path + ".bak"))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(to_dict(), "\t", false) + "\n")
	f.close()
	return OK


func to_dict() -> Dictionary:
	return {"format": FORMAT, "characters": characters.duplicate(true), "moments": moments.duplicate(true)}


## Lê um dicionário, descartando o que estiver fora do formato.
func from_dict(d: Dictionary) -> void:
	characters = {}
	var chars = d.get("characters", {})
	if chars is Dictionary:
		for id in chars:
			var c = chars[id]
			if str(id) != "" and c is Dictionary:
				characters[str(id)] = {"name": str(c.get("name", id)), "color": str(c.get("color", ""))}
	moments = []
	var list = d.get("moments", [])
	if list is Array:
		for m in list:
			if m is Dictionary and str(m.get("id", "")) != "":
				var trigger := _clean_trigger(m.get("trigger", {}))
				if not trigger.is_empty():
					moments.append({"id": str(m["id"]), "trigger": trigger, "lines": _clean_lines(m.get("lines", []))})


static func new_id() -> String:
	return "m%d_%04d" % [int(Time.get_unix_time_from_system()), randi() % 10000]


func find(id: String) -> Dictionary:
	for m in moments:
		if m["id"] == id:
			return m
	return {}


## Momentos ainda não vistos de um tipo (e estação), na ordem da lista.
func moments_for(type: String, station: int, seen: Array) -> Array:
	var out := []
	for m in moments:
		var t: Dictionary = m["trigger"]
		if t["type"] != type or m["id"] in seen or (m["lines"] as Array).is_empty():
			continue
		if type == "start" or int(t.get("station", -1)) == station:
			out.append(m)
	return out


## Distância total (m) de um ponto do trecho na rota (INF se a estação não existe).
static func point_distance(trigger: Dictionary, route: StationTracker) -> float:
	var station := int(trigger.get("station", -1))
	if station < 0 or station >= route.station_count():
		return INF
	var start := 0.0 if station == 0 else route.target_distance(station - 1)
	var end := route.target_distance(station)
	return start + (end - start) * clampf(float(trigger.get("percent", 50.0)), MIN_PERCENT, 100.0) / 100.0


## Pontos do trecho ainda não vistos com from_d < distância <= to_d, em ordem.
func points_between(route: StationTracker, from_d: float, to_d: float, seen: Array) -> Array:
	var found := []
	for m in moments:
		if m["trigger"]["type"] != "point" or m["id"] in seen or (m["lines"] as Array).is_empty():
			continue
		var dist := point_distance(m["trigger"], route)
		if dist > from_d and dist <= to_d:
			found.append([dist, m])
	found.sort_custom(func(a, b): return a[0] < b[0])
	return found.map(func(pair): return pair[1])


## Distância do próximo ponto do trecho não visto depois de from_d (INF se nenhum).
func next_point_after(route: StationTracker, from_d: float, seen: Array) -> float:
	var best := INF
	for m in moments:
		if m["trigger"]["type"] != "point" or m["id"] in seen or (m["lines"] as Array).is_empty():
			continue
		var dist := point_distance(m["trigger"], route)
		if dist > from_d and dist < best:
			best = dist
	return best


## Texto curto do gatilho (para a lista do editor).
static func describe(trigger: Dictionary, route: StationTracker) -> String:
	var type := str(trigger.get("type", ""))
	var station := int(trigger.get("station", -1))
	var name := route.station_name(station) if station >= 0 and station < route.station_count() else "?"
	match type:
		"start":
			return "Início do jogo"
		"arrive":
			return "Chegada: %s" % name
		"depart":
			return "Partida: %s" % name
		"point":
			return str(snappedf(float(trigger.get("percent", 50.0)), 0.1)) + "% até " + name
	return "?"


static func _clean_trigger(t) -> Dictionary:
	if not (t is Dictionary) or not (str(t.get("type", "")) in TRIGGERS):
		return {}
	var type := str(t["type"])
	if type == "start":
		return {"type": type}
	var out := {"type": type, "station": maxi(0, int(t.get("station", 0)))}
	if type == "point":
		out["percent"] = clampf(float(t.get("percent", 50.0)), MIN_PERCENT, 100.0)
	return out


static func _clean_lines(list) -> Array:
	var out := []
	if not (list is Array):
		return out
	for l in list:
		if not (l is Dictionary):
			continue
		var portraits := []
		var ps = l.get("portraits", [])
		if ps is Array:
			for p in ps:
				if p is Dictionary and str(p.get("character", "")) != "" and portraits.size() < MAX_PORTRAITS:
					portraits.append({
						"character": str(p["character"]),
						"expression": str(p.get("expression", "normal")),
						"x": float(p.get("x", 640.0)),
						"y": float(p.get("y", 720.0)),
						"scale": clampf(float(p.get("scale", 1.0)), 0.1, 4.0),
						"flip": bool(p.get("flip", false)),
					})
		out.append({"speaker": str(l.get("speaker", "")), "text": str(l.get("text", "")), "portraits": portraits})
	return out
