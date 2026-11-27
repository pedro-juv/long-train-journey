extends Node
## Gera o ícone do jogo a partir da locomotiva desenhada pelo próprio jogo.
## Rodar (precisa de janela, não use --headless):
##   godot --path . res://tests/icon_capture.tscn -- <pasta_de_saida> [fundo]
## (o ícone do jogo usa "fundo": quadrado claro arredondado atrás do trem)
## Grava icon.png (512 px: janela, navegador) e icon.ico (tamanhos do Windows:
## executável e atalho). Para atualizar o ícone do jogo, use a raiz do projeto.
##
## Usa o modo trem flutuante (fundo transparente), esconde tudo que não é a
## locomotiva, recorta pelo contorno e centraliza num quadrado.

## Camadas que ficam visíveis: só a locomotiva (corpo, aros, bielas e luzes).
const KEEP := ["LocoBody", "LocoRims", "LocoFx"]
const SIZE := 512
const ICO_SIZES := [16, 20, 24, 32, 40, 48, 64, 128, 256]
## Folga em volta da locomotiva, em fração do lado do quadrado.
const PADDING := 0.03
## Com fundo ("-- <pasta> fundo"): folga maior e as cores do fundo.
const BADGE_PADDING := 0.1
const BADGE_FILL := Color("efe3c6")
const BADGE_BORDER := Color("a8823f")

var _main: Node


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://icone"
	_main = load("res://scenes/main.tscn").instantiate()
	add_child(_main)
	await get_tree().process_frame
	_main.get_node("PatchNotes").close()   # pode abrir sozinha (versão nova)
	var game := _main.get_node("Game")
	game.set_process(false)                # trem parado: nada de fumaça nem balanço
	game.state.train.current_speed = 0.0
	var view := _main.get_node("TrainView")
	view._on_game_loaded()
	view.set_floating(true)
	view.set_float_zoom(1.4)               # maior zoom: contorno nítido, sem ampliar
	for layer_name in view._layers:
		view._layers[layer_name].visible = layer_name in KEEP
	_main.get_node("HUD").visible = false
	get_viewport().transparent_bg = true
	for i in 30:
		await get_tree().process_frame
	var img := get_viewport().get_texture().get_image()
	img.convert(Image.FORMAT_RGBA8)
	var used := img.get_used_rect()        # contorno do que não é transparente
	if used.size.x <= 0 or used.size.y <= 0:
		push_error("icon_capture: nada desenhado")
		get_tree().quit(1)
		return
	var loco := img.get_region(used)
	var badge := args.size() > 1 and args[1] == "fundo"
	var pad := BADGE_PADDING if badge else PADDING
	var side := int(ceil(maxf(used.size.x, used.size.y) / (1.0 - 2.0 * pad)))
	var square := Image.create(side, side, false, Image.FORMAT_RGBA8)
	square.fill(Color(0, 0, 0, 0))
	if badge:
		_draw_badge(square)
	square.blend_rect(loco, Rect2i(Vector2i.ZERO, used.size), (Vector2i(side, side) - used.size) / 2)
	square.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	DirAccess.make_dir_recursive_absolute(out_dir)
	var err := square.save_png(out_dir.path_join("icon.png"))
	if err == OK:
		err = _save_ico(square, out_dir.path_join("icon.ico"))
	print("icone: %s (contorno %s) -> %s" % ["ok" if err == OK else "erro %d" % err, used.size, out_dir])
	get_tree().quit(0 if err == OK else 1)


## Fundo opcional: quadrado de cantos arredondados cor de papel envelhecido
## com borda de latão (o trem escuro aparece em barras claras e escuras).
func _draw_badge(im: Image) -> void:
	var s := im.get_width()
	var r := s * 0.2
	var border := s * 0.035
	for y in s:
		for x in s:
			# distância até a borda do quadrado arredondado (negativa = dentro)
			var q := Vector2(absf(x + 0.5 - s / 2.0), absf(y + 0.5 - s / 2.0)) - Vector2(s / 2.0 - r, s / 2.0 - r)
			var d := Vector2(maxf(q.x, 0.0), maxf(q.y, 0.0)).length() + minf(maxf(q.x, q.y), 0.0) - r
			if d > 0.5:
				continue
			var c := BADGE_BORDER if d > -border else BADGE_FILL
			c.a = clampf(0.5 - d, 0.0, 1.0)   # borda suave
			im.set_pixel(x, y, c)


## Grava um .ico do Windows: o tamanho 256 em PNG e os menores em bitmap de
## 32 bits (o formato mais compatível). Cada tamanho é reduzido a partir do
## quadrado grande.
func _save_ico(src: Image, path: String) -> Error:
	var pngs: Array[PackedByteArray] = []
	for s in ICO_SIZES:
		var im := src.duplicate() as Image
		im.resize(s, s, Image.INTERPOLATE_LANCZOS)
		pngs.append(im.save_png_to_buffer() if s >= 256 else _dib(im))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_16(0)                  # reservado
	f.store_16(1)                  # tipo: ícone
	f.store_16(ICO_SIZES.size())
	var offset := 6 + 16 * ICO_SIZES.size()
	for i in ICO_SIZES.size():
		var s: int = ICO_SIZES[i]
		f.store_8(0 if s >= 256 else s)   # largura (0 = 256)
		f.store_8(0 if s >= 256 else s)   # altura
		f.store_8(0)                       # sem paleta
		f.store_8(0)                       # reservado
		f.store_16(1)                      # planos
		f.store_16(32)                     # bits por pixel
		f.store_32(pngs[i].size())
		f.store_32(offset)
		offset += pngs[i].size()
	for p in pngs:
		f.store_buffer(p)
	f.close()
	return OK


## Imagem de ícone em bitmap 32 bits (BGRA, de baixo para cima) com a máscara
## de transparência zerada: o canal alfa é que define o contorno.
func _dib(im: Image) -> PackedByteArray:
	var s := im.get_width()
	var mask_row := int(ceil(s / 32.0)) * 4
	var b := StreamPeerBuffer.new()       # little-endian, como o Windows espera
	b.put_u32(40)                         # BITMAPINFOHEADER
	b.put_32(s)
	b.put_32(s * 2)                       # altura dobrada: cores + máscara
	b.put_u16(1)
	b.put_u16(32)
	b.put_u32(0)                          # sem compressão
	b.put_u32(s * s * 4 + mask_row * s)
	for i in 4:
		b.put_u32(0)
	for y in range(s - 1, -1, -1):
		for x in s:
			var c := im.get_pixel(x, y)
			b.put_u8(c.b8)
			b.put_u8(c.g8)
			b.put_u8(c.r8)
			b.put_u8(c.a8)
	for i in mask_row * s:
		b.put_u8(0)
	return b.data_array
