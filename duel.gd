extends RefCounted

var points = []
var cpu = []
var hand = range(1, 10)
var remaining = 100
var plays = []
var results = []
var yours = 0
var theirs = 0
var lost = 0

var deal_rng = RandomNumberGenerator.new()

func prize_values(mask):
	var values = []
	for p in range(1,25):
		if mask & (1 << (p-1)):
			values.append(p)
	return values

func _init(schedule = []):
	deal_rng.randomize()
	if schedule.is_empty():
		var sets = JSON.parse_string(FileAccess.get_file_as_string("res://ai/sets.json"))
		var chosen_mask = int(sets[deal_rng.randi_range(0,sets.size()-1)])
		points = prize_values(chosen_mask)
		for i in range(points.size()-1,0,-1):
			var j = deal_rng.randi_range(0,i)
			var tmp = points[i]
			points[i] = points[j]
			points[j] = tmp
	else:
		points = schedule.duplicate()

func observation():
	var outcomes = []
	for r in results:
		outcomes.append(-r)
	return {"used":cpu.duplicate(),"out":outcomes,"d":theirs-yours,
		"stakes":points.slice(0,plays.size()+1)}

func commit_card(selected):
	assert(selected in hand and cpu.size() == plays.size())
	cpu.append(selected)
	hand.erase(selected)

func judge(a, b):
	if a == b:
		return 0
	if a + b == 10:
		return 1 if a < b else -1
	return 1 if a > b else -1

func play(card):
	var i = plays.size()
	if i >= 9 or i >= cpu.size() or card in plays or card < 1 or card > 9:
		return
	var result = judge(card, cpu[i])
	plays.append(card)
	results.append(result)
	if result == 1:
		yours += points[i]
	elif result == -1:
		theirs += points[i]
	else:
		lost += points[i]
	remaining -= points[i]

func visible_cpu_card(index):
	if index >= 0 and index < results.size() and results[index] == 0:
		return cpu[index]
	return null

# Match results are available only after all nine rounds have been played.
func match_result():
	if plays.size() < 9:
		return null
	if yours == theirs:
		return 0
	return 1 if yours > theirs else -1
