extends "res://ai/engine.gd"
# Original Lv.3 strategy, adapted to the same observation-only interface.
var beliefs = {511:1.0}
var prize_worlds = []
var hand = []
var remaining = 100
var theirs = 0
var yours = 0

func legacy_weights(cards, stake, pool):
	var bias = clampf((stake * cards.size() / float(pool) - 1.0) * 1.6, -2.0, 2.0)
	var values = []
	var total = 0.0
	for n in cards:
		var w = exp(bias * (n - 5) / 4.0)
		values.append(w)
		total += w
	for k in range(cards.size()):
		values[k] = 0.30 / cards.size() + 0.70 * values[k] / total
	return values

func legacy_observe(own, outcome, stake, pool):
	var updated = {}
	var total = 0.0
	for mask in beliefs:
		var cards = card_list(mask)
		var probs = legacy_weights(cards, stake, pool)
		for k in range(cards.size()):
			var n = cards[k]
			if judge(n, own) != outcome:
				continue
			var left = mask ^ (1 << (n - 1))
			var mass = beliefs[mask] * probs[k]
			updated[left] = updated.get(left, 0.0) + mass
			total += mass
	for mask in updated:
		updated[mask] /= total
	beliefs = updated

func legacy_prizes(stake):
	var prizes = vals(prize_worlds[rng.randi_range(0,prize_worlds.size()-1)])
	shuffle_private(prizes)
	prizes.push_front(stake)
	return prizes

func legacy_cards():
	var ticket = rng.randf()
	for mask in beliefs:
		ticket -= beliefs[mask]
		if ticket <= 0.0:
			return card_list(mask)
	return card_list(beliefs.keys().back())

func legacy_search(stake, trials, tree):
	var estimates = {}
	if hand.size() == 1:
		return hand[0]
	var margins = {}
	var nine_chance = 0.0
	for mask in beliefs:
		if mask & 256:
			nine_chance += beliefs[mask]
	for c in hand:
		estimates[c] = 0.0
		margins[c] = 0
	for trial in range(trials):
		await checkpoint(tree)
		var prizes = legacy_prizes(stake)
		var opponent = legacy_cards()
		var replies = []
		var ranks = []
		var pool = remaining
		var style = rng.randf()
		for p in prizes:
			var size_left = opponent.size()
			var avg = pool / float(size_left)
			var rank = clampf(0.5 + (p - avg) / 19.0, 0.0, 1.0)
			ranks.append(rank)
			var target = clampf(rank + rng.randf_range(-0.19, 0.19), 0.0, 1.0)
			if style < 0.20:
				target = rng.randf()
			elif style < 0.45:
				target = 1.0 if p >= avg else 0.0
			var idx = min(int(target * size_left), size_left - 1)
			replies.append(opponent.pop_at(idx))
			pool -= p
		for c in hand:
			var available = hand.duplicate()
			available.erase(c)
			var lead = theirs - yours + stake * judge(c, replies[0])
			var reserve = nine_chance > 0.55 and not (c == 9 and replies[0] == 9)
			for j in range(1, prizes.size()):
				var idx = min(int(ranks[j] * available.size()), available.size() - 1)
				if reserve and available[0] == 1 and available.size() > 1:
					if ranks[j] > 0.90 and available.back() < 9:
						idx = 0
					elif idx == 0 and available[1] <= 4:
						idx = 1
				var chosen = available.pop_at(idx)
				lead += prizes[j] * judge(chosen, replies[j])
				if chosen == 9 and replies[j] == 9:
					reserve = false
			estimates[c] += 1.0 if lead > 0 else (0.5 if lead == 0 else 0.0)
			margins[c] += lead
	var best = hand[0]
	for c in hand:
		if estimates[c] > estimates[best] or (estimates[c] == estimates[best] and margins[c] > margins[best]):
			best = c
	return best


func solve(o,seed_value = null,trials = 384,ms = 0,tree = null):
	reset_clock()
	if seed_value == null:
		rng.randomize()
	else:
		rng.seed = int(seed_value)
	beliefs = {511:1.0}
	hand = ALL.duplicate()
	remaining = 100
	theirs = o.d
	yours = 0
	for i in range(o.used.size()):
		var c = o.used[i]
		legacy_observe(c,-o.out[i],o.stakes[i],remaining)
		remaining -= o.stakes[i]
		hand.erase(c)
		await checkpoint(tree)
	prize_worlds = await worlds(o.stakes,tree)
	var card = await legacy_search(o.stakes.back(),maxi(1,trials),tree)
	await checkpoint(tree)
	return {"card":card,"ms":active_usec/1000.0,"trials":trials,"version":"Lv.3"}
