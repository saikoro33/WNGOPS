extends SceneTree

const AIEngine = preload("res://ai/engine.gd")
const Legacy = preload("res://ai/legacy.gd")
const Duel = preload("res://duel.gd")
var failures = 0

func _initialize():
	call_deferred("run_tests")

func check(ok, message):
	if not ok:
		failures += 1
		push_error(message)

func integers(values):
	var a = []
	for v in values:
		a.append(int(v))
	return a

func fixture_observation(o):
	return {"used":integers(o.used),"out":integers(o.out),"stakes":integers(o.stakes),
		"d":int(o.d)}

func equal_expected(actual, expected, path):
	if expected is Dictionary:
		for key in expected:
			if not (actual is Dictionary) or not actual.has(key):
				check(false,path+" missing "+str(key))
			else:
				equal_expected(actual[key],expected[key],path+"/"+str(key))
	elif expected is Array:
		if not (actual is Array) or actual.size()!=expected.size():
			check(false,path+" array size differs")
		else:
			for i in range(expected.size()):
				equal_expected(actual[i],expected[i],path+"/"+str(i))
	elif expected is float or expected is int:
		check(absf(float(actual)-float(expected))<0.000001,path+" actual="+str(actual)+" expected="+str(expected))
	else:
		check(actual==expected,path+" differs")

func make_state(deal, prior, current):
	var g = Duel.new(deal)
	g.commit_card(8)
	g.play(prior[0])
	g.commit_card(9)
	g.play(prior[1])
	# Player's pending input belongs to the UI, not the CPU observation.
	return {"game":g,"hidden_input":current}

func stable_report(report):
	var copy = report.duplicate(true)
	copy.erase("ms")
	return copy

func run_tests():
	var data = JSON.parse_string(FileAccess.get_file_as_string("res://tests/reference.json"))
	var deal = integers(data.deal)
	var other = integers(data.other)
	var changed_bands = integers(data.other_different_bands)
	var engine = AIEngine.new()
	check(engine.sets.size()==23546,"prize count")
	var unique_sets = {}
	var band_types = {}
	for m in engine.sets:
		var vv = engine.vals(m)
		var total = 0
		for v in vv:
			total += v
		check(vv.size()==9 and total==100,"invalid set")
		unique_sets[m] = true
		band_types[str(engine.bands(m))] = true
	check(unique_sets.size()==23546 and band_types.size()==17,"unique sets / HML types")
	for a in range(1,10):
		for b in range(1,10):
			var expected = 0 if a==b else (1 if ((a<b and a+b==10) or (a>b and a+b!=10)) else -1)
			check(engine.judge(a,b)==expected,"judge")
	var base = make_state(deal,[3,4],5)
	var obs = base.game.observation()
	check(not obs.has("counts") and obs.keys().size()==4,"only public observation fields")
	for variant in [make_state(deal,[4,3],5),make_state(deal,[6,7],5),make_state(deal,[3,4],1),make_state(other,[3,4],5),make_state(changed_bands,[3,4],5)]:
		check(obs==variant.game.observation(),"worlds must have equal public observations")
		var x = await AIEngine.new().solve(obs,1984,16)
		var y = await AIEngine.new().solve(variant.game.observation(),1984,16)
		check(stable_report(x)==stable_report(y),"Lv.4 hidden-history/hand/current/deal isolation")
		var l = await Legacy.new().solve(obs,1984,32)
		var r = await Legacy.new().solve(variant.game.observation(),1984,32)
		check(stable_report(l)==stable_report(r),"Lv.3 isolation")
	var g = Duel.new(deal)
	for c in range(1,10):
		g.commit_card(c)
		g.play(c)
		check(g.visible_cpu_card(c-1)==c,"draw must reveal both")
		check(g.lost+g.yours+g.theirs+g.remaining==100,"point conservation")
		if c<9:
			check(g.match_result()==null,"must play all nine rounds")
	check(g.match_result()==0 and g.lost==100,"nine draws")
	var decisive = Duel.new(deal)
	decisive.commit_card(9)
	decisive.play(1)
	check(decisive.yours==deal[0] and decisive.visible_cpu_card(0)==null,"reversal and privacy")
	for i in range(data.fixtures.size()):
		var fixture = data.fixtures[i]
		var o = fixture_observation(fixture.observation)
		var report = await AIEngine.new().solve(o,1984,16)
		equal_expected(report,fixture.expected,"reference "+str(i))
		var sum_weights = 0.0
		for c in report.candidates.values():
			sum_weights += c.select
			check(c.utility>=-0.00000001 and c.utility<=1.00000001,"utility range")
		check(absf(sum_weights-1.0)<0.000001,"selection sums")
	print("WNGOPS tests: ", "PASS" if failures==0 else "FAIL", " / failures=",failures)
	quit(0 if failures==0 else 1)
