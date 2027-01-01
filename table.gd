extends Control

const Duel = preload("res://duel.gd")
const INK = Color("071818")
const FELT = Color("10352f")
const GOLD = Color("e5be75")
const EDGE = Color("486258")
const IVORY = Color("fff1ce")
const FADE = Color("b1c5b9")
const JADE = Color("66e3b7")
const ROSE = Color("ff967f")
const RULE = Rect2(1084,32,140,46)
const START = Rect2(465,570,350,68)
const AGAIN = Rect2(651,673,285,62)
const HOME = Rect2(344,673,285,62)
const CLOSE = Rect2(490,620,300,60)
enum Screen { TITLE, PLAY, RESULT }
var screen = Screen.TITLE
var game
var guide = false
var focus_id = ""
var font = SystemFont.new()
var display = SystemFont.new()
var progress = 0.0
var paused_input = false
var motion: Tween
const AIEngine = preload("res://ai/engine.gd")
const Legacy = preload("res://ai/legacy.gd")
var config = {}
var thinking = false
var legacy = false
var pending = 0
@onready var bgm: AudioStreamPlayer = $MatchBGM

func begin_turn():
	thinking = true
	pending = 0
	# Copy only public information before accepting the player's input.
	var obs = game.observation().duplicate(true)
	var seed_value = config.get("seed",null)
	if seed_value != null:
		seed_value = int(seed_value)+obs.used.size()
	var searcher = Legacy.new() if legacy else AIEngine.new()
	searcher.slice_usec = int(config.get("slice_usec",5000))
	await get_tree().process_frame
	var answer = await searcher.solve(obs,seed_value,int(config.get("legacy_trials",768) if legacy else config.get("trials",384)),0 if legacy else int(config.get("ms",550)),get_tree())
	assert(int(answer.card) in game.hand)
	if config.get("log",false):
		print(JSON.stringify(answer))
	game.commit_card(int(answer.card))
	thinking = false
	queue_redraw()

func _process(_delta):
	if pending != 0 and not thinking and not paused_input and not guide:
		var move = pending
		pending = 0
		activate(str(move))

func _ready():
	# Configure the complete supplied song before attaching the stream.
	# Play only in response to a game-start input (or rematch).
	var track: AudioStreamOggVorbis = preload("res://audio/match_bgm.ogg")
	track.loop = true
	track.loop_offset = 0.0
	bgm.stream = track
	var settings = JSON.parse_string(FileAccess.get_file_as_string("res://ai/config.json"))
	if settings is Dictionary:
		config = settings
	legacy = config.get("legacy",false)
	font.font_names = PackedStringArray(["Yu Gothic","Hiragino Sans","Noto Sans CJK JP","Meiryo","Arial"])
	display.font_names = PackedStringArray(["Georgia","Times New Roman","Liberation Serif","DejaVu Serif"])
	if OS.has_feature("web"):
		font = preload("res://fonts/NGOPS-Sans.otf")
		display = preload("res://fonts/NGOPS-Serif.ttf")
	animate()

func animate():
	if motion:
		motion.kill()
	progress = 0.0
	motion = create_tween()
	motion.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	motion.tween_method(fade_in,0.0,1.0,0.38)
	queue_redraw()

func fade_in(v):
	progress = v
	queue_redraw()

func slot(n):
	return Rect2(59 + (n-1)*130,513,122,181)

func hit(p):
	if guide:
		return "close" if CLOSE.has_point(p) else ""
	if RULE.has_point(p):
		return "rules"
	if screen == Screen.TITLE:
		return "start" if START.has_point(p) else ""
	if screen == Screen.RESULT:
		if AGAIN.has_point(p):
			return "again"
		return "home" if HOME.has_point(p) else ""
	for n in range(1,10):
		if slot(n).has_point(p) and n not in game.plays:
			return str(n)
	return ""

func _gui_input(event):
	if paused_input:
		return
	if event is InputEventMouseMotion or event is InputEventMouseButton:
		var item = hit(event.position)
		if focus_id != item:
			focus_id = item
			mouse_default_cursor_shape = CURSOR_ARROW if item == "" else CURSOR_POINTING_HAND
			queue_redraw()
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			activate(item)

func _input(event):
	if paused_input or not (event is InputEventKey) or not event.pressed or event.echo:
		return
	var key = event.keycode
	if guide:
		if key in [KEY_R,KEY_ESCAPE,KEY_ENTER,KEY_KP_ENTER]:
			activate("close")
	elif key == KEY_R:
		activate("rules")
	elif screen == Screen.PLAY and key >= KEY_1 and key <= KEY_9:
		activate(str(key - KEY_0))
	elif screen != Screen.PLAY and key in [KEY_ENTER,KEY_KP_ENTER]:
		activate("again" if screen == Screen.RESULT else "start")
	elif screen == Screen.RESULT and key == KEY_ESCAPE:
		activate("home")

func activate(item):
	if item == "" or paused_input:
		return
	focus_id = ""
	mouse_default_cursor_shape = CURSOR_ARROW
	if pending != 0:
		return
	if item in ["rules","close"]:
		guide = item == "rules"
	elif (screen == Screen.TITLE and item == "start") or (screen == Screen.RESULT and item == "again"):
		game = Duel.new()
		screen = Screen.PLAY
		bgm.play(0.0)
		begin_turn()
		animate()
	elif item == "home" and screen == Screen.RESULT:
		bgm.stop()
		screen = Screen.TITLE
		game = null
		animate()
	elif screen == Screen.PLAY:
		var n = int(item)
		if n in game.plays or n < 1 or n > 9:
			return
		if thinking:
			pending = n
			queue_redraw()
			return
		paused_input = true
		game.play(n)
		if game.plays.size() < 9:
			begin_turn()
		animate()
		if game.plays.size() == 9:
			bgm.stop()
			await get_tree().create_timer(0.85).timeout
			screen = Screen.RESULT
			animate()
		else:
			await get_tree().create_timer(0.18).timeout
		paused_input = false
	queue_redraw()

func panel(rect,fill,edge = Color.TRANSPARENT,radius = 9):
	var style = StyleBoxFlat.new()
	style.bg_color = fill
	style.set_corner_radius_all(radius)
	style.set_border_width_all(1)
	style.border_color = edge
	draw_style_box(style,rect)

func txt(value,x,y,w,px,tint,serif = false):
	var face = display if serif else font
	draw_string(face,Vector2(x,y),str(value),HORIZONTAL_ALIGNMENT_CENTER,w,px,tint)

func gem(x,y,r,tint):
	draw_colored_polygon(PackedVector2Array([Vector2(x,y-r),Vector2(x+r*0.72,y),Vector2(x,y+r),Vector2(x-r*0.72,y)]),tint)

func rule_line(x,y,w):
	draw_line(Vector2(x,y),Vector2(x+w,y),EDGE,1)
	gem(x+w/2.0,y,5,GOLD)

func button(rect,id,caption,primary = false):
	var hot = focus_id == id
	var bg = (IVORY if hot else GOLD) if primary else (FELT if hot else INK)
	panel(rect,bg,GOLD if primary or hot else EDGE,8)
	txt(caption,rect.position.x,rect.get_center().y+7,rect.size.x,21 if primary else 18,INK if primary else IVORY)

func backdrop():
	draw_rect(Rect2(0,0,1280,800),INK)
	var mid = Vector2(640,320)
	for i in range(32):
		draw_circle(mid,825-i*24,INK.lerp(FELT,float(i)/32))
	for i in range(3):
		var radius = 470+i*9
		draw_arc(mid,radius,0,TAU,160,Color(GOLD,0.07),1,true)
	for i in range(96):
		var v = Vector2.from_angle(TAU*i/96)
		draw_line(mid+v*443,mid+v*(468 if i%4==0 else 452),Color(GOLD,0.13),1,true)
	draw_rect(Rect2(15,15,1250,770),Color(GOLD,0.26),false,1)
	for x in [15,1265]:
		for y in [15,785]:
			gem(x,y,6,GOLD)

func card(center,n,angle,scale_value,hot = false):
	draw_set_transform(center,angle,Vector2.ONE*scale_value)
	var rect = Rect2(-61,-90,122,180)
	panel(Rect2(-59,-84,122,180),Color(0,0,0,0.32))
	var back = n == 0
	panel(rect,FELT if back else (Color("ffdfa0") if hot else IVORY),GOLD)
	panel(rect.grow(-6),Color.TRANSPARENT,GOLD if back else Color("b59d71"),5)
	if back:
		for k in range(1,10):
			var a = k*5
			draw_polyline(PackedVector2Array([Vector2(0,-a*1.6),Vector2(a,0),Vector2(0,a*1.6),Vector2(-a,0),Vector2(0,-a*1.6)]),Color(GOLD,0.48),1,true)
		draw_circle(Vector2.ZERO,23,INK)
		txt("W",-23,11,46,32,GOLD,true)
	else:
		txt(n,-51,-53,26,23,INK,true)
		txt(n,25,70,26,23,INK,true)
		gem(0,-55,6,Color("a37032"))
		gem(0,55,6,Color("a37032"))
		txt(n,-60,28,120,87,INK,true)
	draw_set_transform(Vector2.ZERO,0,Vector2.ONE)

func title_page():
	for i in [-2,2,-1,1,0]:
		card(Vector2(640+i*(63+12*progress),190+abs(i)*19),0 if abs(i)!=1 else (1 if i<0 else 9),i*0.23,1.12)
	txt("W N G O P S",0,442,1280,112,IVORY,true)
	txt("WebNewGOPS",0,471,1280,19,FADE,true)
	rule_line(378,490,524)
	txt("合計が10のときだけ、小さい数字が勝つ。",0,527,1280,23,IVORY)
	button(START,"start","対戦開始   Enter",true)
	txt("現在の配点のみ公開",465,667,350,17,FADE)
	txt("VS  LV.3" if legacy else "VS  LV.4     /     モンテカルロ探索",0,725,1280,17,FADE)

func tone(result):
	return [GOLD,JADE,ROSE][result]

func history(top):
	var r = game.plays.size()
	for i in range(9):
		var x = 59+i*130
		var done = i < r
		var active = i == r
		var tint = tone(game.results[i]) if done else (GOLD if active else FADE)
		panel(Rect2(x,top,122,136),FELT if active else Color("0a2120"),GOLD if active else EDGE)
		txt("R %02d" % (i+1),x,top+24,122,14,tint)
		txt(("%d pt" % game.points[i]) if i <= r else "?",x,top+58,122,27,IVORY if i<=r else EDGE,true)
		if done:
			txt(["引分","勝","負"][game.results[i]],x,top+88,122,18,tint)
			var shown = game.cpu[i] if screen == Screen.RESULT else game.visible_cpu_card(i)
			txt("%d  /  %s" % [game.plays[i],str(shown) if shown != null else "?"],x,top+117,122,18,FADE)
		elif active:
			txt("対戦中",x,top+101,122,17,GOLD)
		else:
			gem(x+61,top+97,6,EDGE)

func match_page():
	var r = game.plays.size()
	txt("ROUND   %02d   /   09" % min(9,r+1),350,66,580,19,GOLD)
	txt("YOU",60,131,320,21,JADE)
	txt("CPU   /   LV.3" if legacy else "CPU   /   LV.4",900,131,320,21,ROSE)
	txt(game.yours,60,219,320,85,IVORY,true)
	txt(game.theirs,900,219,320,85,IVORY,true)
	panel(Rect2(462,102,356,137),INK,GOLD,16)
	txt("今回の配点" if r < 9 else "全ラウンド終了",462,137,356,18,GOLD)
	txt(("%d pt" % game.points[r]) if r < 9 else "FINISH",462,211,356,64,GOLD,true)
	txt("残り配点 %d pt    /    消滅 %d pt" % [game.remaining,game.lost],390,271,500,17,FADE)
	history(294)
	if pending != 0:
		txt("札 %d を選択済み　・　CPU 思考中" % pending,0,479,1280,20,GOLD)
	elif r == 0:
		txt("手札を選択    ·    クリック または 数字キー 1〜9",0,479,1280,20,IVORY)
	else:
		var res = game.results.back()
		var detail = ["引き分け   両者とも %d   /   %d pt 消滅" % [game.plays.back(),game.points[r-1]],"勝利   +%d pt" % game.points[r-1],"敗北   CPU +%d pt" % game.points[r-1]][res]
		txt("第%d戦    %s" % [r,detail],0,479+8*(1-progress),1280,22,tone(res))
	for n in range(1,10):
		var rect = slot(n)
		var center = rect.get_center()
		if n in game.plays:
			panel(rect,Color(INK,0.55),EDGE)
			txt(n,rect.position.x,center.y+5,122,46,EDGE,true)
			txt("使用済",rect.position.x,center.y+40,122,14,FADE)
		else:
			var hot = focus_id == str(n)
			card(center-Vector2(0,14 if hot else 0),n,0,1.0,hot)
	txt("大きい数字が勝ち   /   合計10なら小さい数字が勝ち   /   同じ数字は引き分け",0,749,1280,18,FADE)

func result_page():
	var result = game.match_result()
	txt("MATCH RESULT",380,65,520,17,GOLD)
	txt(["DRAW","VICTORY","DEFEAT"][result],0,187,1280,92,tone(result),true)
	txt(["引き分け","あなたの勝利","あなたの敗北"][result],0,229,1280,21,IVORY)
	txt("YOU",255,283,270,20,JADE)
	txt("CPU   /   LV.3" if legacy else "CPU   /   LV.4",755,283,270,20,ROSE)
	txt(game.yours,255,362,270,82,IVORY,true)
	txt(game.theirs,755,362,270,82,IVORY,true)
	txt("対",590,338,100,24,FADE)
	var left = 220
	var offset = left
	for part in [[game.yours,JADE],[game.lost,GOLD],[game.theirs,ROSE]]:
		var width = part[0] * 8.4
		if width > 0:
			draw_rect(Rect2(offset,385,width*progress,7),part[1])
		offset += width
	txt("%d 勝     %d 敗     %d 引分       /       消滅 %d pt" % [game.results.count(1),game.results.count(-1),game.results.count(0),game.lost],0,432,1280,20,IVORY)
	history(458)
	txt("全9戦のカードを公開   ·   左があなた、右がCPU",0,632,1280,17,FADE)
	button(HOME,"home","タイトルへ")
	button(AGAIN,"again","もう一度対戦",true)

func rules_page():
	draw_rect(Rect2(0,0,1280,800),Color(0,0,0,0.78))
	panel(Rect2(200,78,880,644),INK,GOLD,18)
	txt("遊び方",200,153,880,33,IVORY)
	rule_line(300,188,680)
	var lines = [
		"1〜9の札を各1枚ずつ使い、全9戦の合計得点を競います。",
		"各戦は1〜24 pt、重複なし、総配点100 pt。",
		"現在の配点だけを公開。以降の配点は伏せておきます。",
		"配点を見て1枚を選びます。出した札は再使用できません。",
		"通常は大きい数字が勝ち、勝者がその回の全得点を獲得します。",
		"合計が10のときだけ、小さい数字が勝ちます。",
		"1 ＞ 9　　　 2 ＞ 8　　　 3 ＞ 7　　　 4 ＞ 6",
		"同じ数字は引き分け。両者の札を公開し、配点は消滅します。",
		"全9戦の合計得点で勝敗を決め、全ての札を公開します。"
	]
	for j in range(lines.size()):
		txt(lines[j],220,247+j*39,840,20,GOLD if j in [5,6] else IVORY)
	button(CLOSE,"close","閉じる",true)

func _draw():
	backdrop()
	if screen != Screen.TITLE:
		txt("WNGOPS",42,67,200,29,GOLD,true)
	match screen:
		Screen.TITLE:
			title_page()
		Screen.PLAY:
			match_page()
		Screen.RESULT:
			result_page()
	button(RULE,"rules","ルール   R")
	if guide:
		rules_page()
