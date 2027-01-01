extends SceneTree
const AIEngine = preload("res://ai/engine.gd")
const Legacy = preload("res://ai/legacy.gd")
var rng = RandomNumberGenerator.new()
var engine = AIEngine.new()

func _initialize():
	call_deferred("run_benchmark")

func option(key, default):
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--"+key+"="):
			return arg.get_slice("=",1)
	return default

func obs(deal,hist,seat):
	var used = []
	var outcomes = []
	var d = 0
	for j in range(hist.size()):
		used.append(hist[j][seat])
		var r = engine.judge(hist[j][seat],hist[j][1-seat])
		outcomes.append(r)
		d += r*deal[j]
	return {"used":used,"out":outcomes,"d":d,"stakes":deal.slice(0,hist.size()+1)}

func record():
	var rows = []
	for i in range(9):
		rows.append([0,0,0,0,0,0,0,0,0])
	return {"wins":0,"losses":0,"draws":0,"points":0,"margin":0,"lost":0,"reversals":0,
		"locked_by_R7":0,"sum_ms":0.0,"max_ms":0.0,"by_round":rows,
		"by_band":{"H":[0,0,0,0,0,0,0,0,0],"M":[0,0,0,0,0,0,0,0,0],"L":[0,0,0,0,0,0,0,0,0]}}

func run_benchmark():
	var matches = maxi(1,int(option("matches",4)))
	var trials = maxi(1,int(option("trials",48)))
	var legacy_trials = maxi(1,int(option("legacy-trials",256)))
	var stats = [record(),record()]
	var reference = str(option("reference","false"))=="true"
	var paired = str(option("paired","true"))=="true"
	var reference_deals = JSON.parse_string(FileAccess.get_file_as_string("res://tests/reference_deals.json"))
	if reference and matches>reference_deals.size():
		push_error("Reference has only eight deals")
		quit(1)
		return
	var log = []
	for match_id in range(matches):
		rng.seed = 48000+match_id
		var deal = engine.vals(engine.sets[rng.randi_range(0,engine.sets.size()-1)])
		for i in range(8,0,-1):
			var j = rng.randi_range(0,i)
			var temp = deal[i]
			deal[i] = deal[j]
			deal[j] = temp
		if reference:
			deal = []
			for v in reference_deals[match_id]:
				deal.append(int(v))
		var seed_id = match_id+120 if reference else match_id
		# Paired matches: identical deal, swapped seat and seed allocation.
		for swap in range(2 if paired else 1):
			var hist = []
			var scores = [0,0]
			var locked = false
			var remaining = 100
			var lost = 0
			for j in range(9):
				var pair = []
				for seat in range(2):
					var bot = (seat+swap)%2
					var o = obs(deal,hist,seat)
					var solver = AIEngine.new() if bot==0 else Legacy.new()
					var ans = await solver.solve(o,100000*seed_id+2*j+seat,trials if bot==0 else legacy_trials)
					if ans.card in o.used or ans.card<1 or ans.card>9:
						push_error("Illegal AI move")
						quit(1)
						return
					pair.append(ans.card)
					var s = stats[bot]
					s.sum_ms += ans.ms
					s.max_ms = maxf(s.max_ms,ans.ms)
					s.by_round[j][ans.card-1] += 1
					s.by_band[["L","M","H"][int((deal[j]-1)/8)]][ans.card-1] += 1
					log.append({"match":match_id,"swap":swap,"round":j+1,"bot":"Lv4" if bot==0 else "Lv3","observation":o,"card":ans.card,"ms":ans.ms})
				hist.append(pair)
				var outcome = engine.judge(pair[0],pair[1])
				remaining -= deal[j]
				if outcome==0:
					lost += deal[j]
				else:
					scores[0 if outcome==1 else 1] += deal[j]
				for seat in range(2):
					if pair[seat]<=4 and pair[0]+pair[1]==10:
						stats[(seat+swap)%2].reversals += 1
				if not locked and j<7 and abs(scores[0]-scores[1])>remaining:
					locked = true
			for seat in range(2):
				var s = stats[(seat+swap)%2]
				var d = scores[seat]-scores[1-seat]
				s.wins += int(d>0)
				s.losses += int(d<0)
				s.draws += int(d==0)
				s.points += scores[seat]
				s.margin += d
				s.lost += lost
				s.locked_by_R7 += int(locked)
			print("Completed pair ",match_id+1," / ",matches," seat order ",swap)
	var n = (2 if paired else 1)*matches
	for s in stats:
		s["win_rate"] = float(s.wins)/n
		s["draw_rate"] = float(s.draws)/n
		s["loss_rate"] = float(s.losses)/n
		s["avg_points"] = float(s.points)/n
		s["avg_margin"] = float(s.margin)/n
		s["avg_lost"] = float(s.lost)/n
		s["reverse_rate"] = float(s.reversals)/(4*n)
		s["locked_rate"] = float(s.locked_by_R7)/n
		s["mean_ms"] = s.sum_ms/(9*n)
	var result = {"matches":n,"reference_deals":reference,"paired":paired,"mode":"normal","trials":trials,"legacy_trials":legacy_trials,"Lv4":stats[0],"Lv3":stats[1],"moves":log}
	var f = FileAccess.open("res://benchmark.json",FileAccess.WRITE)
	if f==null:
		push_error("Cannot write benchmark.json")
		quit(1)
		return
	f.store_string(JSON.stringify(result,"  "))
	f.close()
	print(JSON.stringify({"matches":n,"Lv4":stats[0],"Lv3":stats[1]}))
	quit()
