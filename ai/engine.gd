extends RefCounted
# Public observation only. Each instance owns independent RNG and caches.
const MODELS = ["Random","Greedy","Proportional","Conservative","Counter","HML","Aggressive","Defensive","Strategic","Reserve"]
const ALL = [1,2,3,4,5,6,7,8,9]
const FRESH = [0.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0,1.0]
var sets = []
var rng = RandomNumberGenerator.new()
var world_cache = {}
var forecast_cache = {}
var policy_cache = {}
var active_usec = 0
var last_usec = 0
var frame_start = 0
var slice_usec = 5000

func _init():
	sets = JSON.parse_string(FileAccess.get_file_as_string("res://ai/sets.json"))
	for i in range(sets.size()):
		sets[i] = int(sets[i])

func reset_clock():
	active_usec = 0
	last_usec = Time.get_ticks_usec()
	frame_start = last_usec

func checkpoint(tree):
	var now = Time.get_ticks_usec()
	active_usec += now-last_usec
	last_usec = now
	if tree != null and now-frame_start >= slice_usec:
		await tree.process_frame
		last_usec = Time.get_ticks_usec()
		frame_start = last_usec

func judge(a,b):
	if a == b:
		return 0
	return (1 if a>b else -1) * (-1 if a+b==10 else 1)

func without(h,c):
	var out = h.duplicate()
	out.erase(c)
	return out

func card_list(mask):
	var out = []
	for n in ALL:
		if mask & (1 << (n-1)):
			out.append(n)
	return out

func mask_of(h):
	var m = 0
	for x in h:
		m |= 1 << (int(x)-1)
	return m

func vals(m):
	var out = []
	for i in range(24):
		if m & (1 << i):
			out.append(i+1)
	return out

func bands(m):
	var out = [0,0,0]
	for i in range(3):
		var bits = (m >> (i*8)) & 255
		while bits != 0:
			bits &= bits-1
			out[i] += 1
	return out

func worlds(stakes, tree = null):
	var seen = mask_of(stakes)
	var key = seen
	if world_cache.has(key):
		return world_cache[key]
	var out = []
	for i in range(sets.size()):
		var m = sets[i]
		if (m & seen) == seen:
			out.append(m ^ seen)
		if i % 512 == 0:
			await checkpoint(tree)
	world_cache[key] = out
	return out

func stats(ws, v, tree = null):
	var hist = []
	for i in range(3):
		hist.append([0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0,0.0])
	var hi = 0.0
	var lo = 0.0
	var top = 0.0
	var big = 0.0
	for j in range(ws.size()):
		var m = ws[j]
		var b = bands(m)
		for i in range(3):
			hist[i][b[i]] += 1.0
		var vv = vals(m)
		var highest = vv.back() if not vv.is_empty() else 0
		hi += highest
		lo += vv.front() if not vv.is_empty() else 0
		top += int(highest < v)
		big += int(highest >= 20)
		if j % 128 == 0:
			await checkpoint(tree)
	var n = float(ws.size())
	assert(n>0)
	for row in hist:
		for i in range(9):
			row[i] /= n
	return {"L":hist[0],"M":hist[1],"H":hist[2],"maximum":hi/n,"minimum":lo/n,
		"highest":top/n,"lastH":int(v>=17)*hist[2][0],"lastL":int(v<=8)*hist[0][0],"over19":big/n}

func expected(hist):
	var value = 0.0
	for i in range(hist.size()):
		value += i*hist[i]
	return value

func norm(values):
	var total = 0.0
	for x in values:
		total += x
	var p = []
	for x in values:
		p.append(x/total)
	return p

func soft(values):
	var peak = values.max()
	var exps = []
	for x in values:
		exps.append(exp(x-peak))
	var p = norm(exps)
	for i in range(p.size()):
		p[i] = 0.94*p[i]+0.06/p.size()
	return p

func pick(h,p,ticket):
	for i in range(h.size()):
		ticket -= p[i]
		if ticket <= 0.0:
			return h[i]
	return h.back()

func update(q,c,r):
	var a = []
	var total = 0.0
	for x in ALL:
		if q[x]>0 and judge(c,x)==r:
			a.append(x)
			total += q[x]
	if a.is_empty():
		return q
	var z = q.duplicate()
	for x in a:
		z[x] = maxf(0.001,q[x]*(1.0-1.0/total)) if a.size()>1 else 0.0
	return z

func threat_list(q):
	var t = []
	for x in ALL:
		if q[x]>0:
			t.append(x)
	return ALL if t.is_empty() else t

func predict(level,q,rank,t):
	var raw = []
	for x in t:
		raw.append(q[x]+1e-8 if level==0 else (q[x]+1e-8)*exp((rank-0.5)*(x-5)*1.35))
	if level>=2:
		var predicted = []
		for x in ALL:
			predicted.append(exp((rank-0.5)*(x-5)*1.35))
		predicted = norm(predicted)
		if level==3:
			var simple = norm(raw)
			var scores = []
			for y in ALL:
				var edge = 0.0
				for i in range(t.size()):
					edge += simple[i]*judge(y,t[i])
				scores.append(3.0*edge)
			predicted = soft(scores)
		for i in range(t.size()):
			var response = 0.0
			for y in ALL:
				response += predicted[y-1]*judge(t[i],y)
			raw[i] *= exp(1.4*response)
	return norm(raw)

func forecast_probs(model,q,rank,t):
	var key = [model,q,rank]
	if forecast_cache.has(key):
		return forecast_cache[key]
	var levels = [0,1]
	match model:
		1: levels = [0]
		4: levels = [1]
		8: levels = [0,1,2,3]
	var probs = []
	probs.resize(t.size())
	probs.fill(0.0)
	for level in levels:
		var p = predict(level,q,rank,t)
		for i in range(p.size()):
			probs[i] += p[i]/levels.size()
	if forecast_cache.size()>=16000:
		forecast_cache.clear()
	forecast_cache[key] = probs
	return probs

func policy(model,h,q,d,ctx):
	var key = [model,h,q,d,ctx]
	if policy_cache.has(key):
		return policy_cache[key]
	var v = ctx[0]
	var R = ctx[1]
	var n = ctx[2]
	var H = ctx[3]
	var L = ctx[4]
	if model==0 or h.size()==1:
		var flat = []
		flat.resize(h.size())
		flat.fill(1.0/h.size())
		return flat
	var rank = clampf(0.5+(v-float(R)/n)/19.0,0,1)
	var pressure = rank+0.11*int(H<0.5 and v>=9)-0.11*H/n+0.06*L/n
	var t = threat_list(q)
	var probs = forecast_probs(model if model in [1,4,8] else 5,q,rank,t)
	var scores = []
	for i in range(h.size()):
		var c = h[i]
		var power = float(i)/maxi(1,h.size()-1)
		var edge = 0.0
		var draw = 0.0
		var utility = 0.0
		for j in range(t.size()):
			var result = judge(c,t[j])
			edge += probs[j]*result
			if c==t[j]:
				draw = probs[j]
			if model==8:
				utility += probs[j]*tanh((d+v*result)/maxf(1,(R-v)/sqrt(float(n))))
		var special = q[10-c] if c<5 else 0.0
		var save = (0.5-pressure)*(power+special*(0.25+0.3*H/n))
		var score = 0.0
		match model:
			9:
				var target = mini(h.size()-1,int(rank*h.size()))
				if h[0]==1 and q[9]>0.48 and h.size()>1:
					if rank>0.88 and n>=6:
						target = 0
					elif target==0 and h[1]<=4:
						target = 1
				score = -2.7*abs(target-i)+0.4*edge
			1: score = 4*edge
			2: score = -8*abs(rank-power)
			3: score = -7*abs(maxf(0,rank-0.19)-power)-save
			4: score = 3*edge+special*rank*(4 if c==1 else 2)-save
			5: score = -5*abs(pressure-power)+2*edge-3*save+special*rank*(2 if c==1 else 0.5)
			6: score = (3+maxf(0,-d)/maxf(1,R)*5)*edge-3*save
			7: score = 3*edge+draw*(3 if d>0 else -1)-3*save
			_: score = 4*utility+edge-5*save
		scores.append(score)
	var p = soft(scores)
	if policy_cache.size()>=16000:
		policy_cache.clear()
	policy_cache[key] = p
	return p

# History likelihoods are merged by remaining hand and model.
func infer(o,tree = null):
	var states = {}
	for k in range(MODELS.size()):
		states[511*10+k] = 0.73/9.0 if k<9 else 0.27
	var views = {511:FRESH}
	var R = 100
	var d = 0
	for i in range(o.used.size()):
		var c = o.used[i]
		var r = o.out[i]
		var v = o.stakes[i]
		var ws = await worlds(o.stakes.slice(0,i+1),tree)
		var st = await stats(ws,v,tree)
		var H = expected(st.H)
		var L = expected(st.L)
		var ctx = [v,R,9-i,H,L]
		var after = {}
		var sums = {}
		var mass = {}
		var processed = 0
		for key in states:
			var mask = int(key/10)
			var k = key%10
			var h = card_list(mask)
			var q = views[mask]
			var probs = policy(k,h,q,-d,ctx)
			for j in range(h.size()):
				var x = h[j]
				if judge(c,x)!=r:
					continue
				var z = mask ^ (1 << (x-1))
				var weight = states[key]*probs[j]
				var dest = z*10+k
				after[dest] = after.get(dest,0.0)+weight
				mass[z] = mass.get(z,0.0)+weight
				if not sums.has(z):
					sums[z] = FRESH.duplicate()
					sums[z].fill(0.0)
				var changed = update(q,x,-r)
				for a in range(10):
					sums[z][a] += weight*changed[a]
			processed += 1
			if processed%8==0:
				await checkpoint(tree)
		assert(not after.is_empty(),"Inconsistent public history")
		views = {}
		for mask in sums:
			var row = sums[mask]
			for j in range(10):
				row[j] /= mass[mask]
			views[mask] = row
		var total = 0.0
		for w in after.values():
			total += w
		for key in after:
			after[key] /= total
		states = after
		d += r*v
		R -= v
	var hm = {}
	for key in states:
		var mask = int(key/10)
		hm[mask] = hm.get(mask,0.0)+states[key]
	var smooth = 0.22/(1+o.used.size())
	for key in states:
		states[key] = (1-smooth)*states[key]+smooth*hm[int(key/10)]/MODELS.size()
	return [states,views]

func terminal(d):
	return [1.0 if d>0 else 0.0,1.0 if d==0 else 0.0,float(d)]

func utility(row):
	return row[0]+0.5*row[1]

func add_row(row,value,weight):
	for i in range(3):
		row[i] += value[i]*weight

func shuffle_private(a):
	for i in range(a.size()-1,0,-1):
		var j = rng.randi_range(0,i)
		var tmp = a[i]
		a[i] = a[j]
		a[j] = tmp

func solve(o,seed_value = null,trials = 384,ms = 0,tree = null):
	reset_clock()
	if seed_value == null:
		rng.randomize()
	else:
		rng.seed = int(seed_value)
	world_cache.clear()
	policy_cache.clear()
	forecast_cache.clear()
	var stakes = o.stakes
	var v = stakes.back()
	var d = o.d
	var R = 100
	for i in range(stakes.size()-1):
		R -= stakes[i]
	var hand = ALL.duplicate()
	for c in o.used:
		hand.erase(c)
	var n = hand.size()
	var ws = await worlds(stakes,tree)
	var st = await stats(ws,v,tree)
	var H = expected(st.H)
	var L = expected(st.L)
	var ctx = [v,R,n,H,L]
	var inferred = await infer(o,tree)
	var states = inferred[0]
	var views = inferred[1]
	var models = {}
	var presence = FRESH.duplicate()
	presence.fill(0.0)
	var now = presence.duplicate()
	var atoms = []
	var weights = []
	var cdf = []
	var total = 0.0
	var processed = 0
	for key in states:
		var mask = int(key/10)
		var k = key%10
		var h = card_list(mask)
		var w = states[key]
		models[MODELS[k]] = models.get(MODELS[k],0.0)+w
		for x in h:
			presence[x] += w
		var probs = policy(k,h,views[mask],-d,ctx)
		for j in range(h.size()):
			var x = h[j]
			var weight = w*probs[j]
			now[x] += weight
			atoms.append([h,k,x,mask])
			weights.append(weight)
			total += weight
			cdf.append(total)
		processed += 1
		if processed%8==0:
			await checkpoint(tree)
	var rows = {}
	for c in hand:
		rows[c] = [0.0,0.0,0.0]
	var N = 0
	if n<=3:
		var orders = []
		if n==3:
			for mask in ws:
				var p = vals(mask)
				orders.append([p[0],p[1]])
				orders.append([p[1],p[0]])
		for c in hand:
			var groups = {}
			var left = without(hand,c)
			for at in range(atoms.size()):
				var atom = atoms[at]
				var h = atom[0]
				var k = atom[1]
				var x = atom[2]
				var w = weights[at]
				var r = judge(c,x)
				var lead = d+r*v
				if n==1:
					add_row(rows[c],terminal(lead),w)
					N += 1
					continue
				var other = without(h,x)
				if n==2:
					add_row(rows[c],terminal(lead+(R-v)*judge(left[0],other[0])),w)
					N += 1
					continue
				var next_view = update(views[atom[3]],x,-r)
				for order in orders:
					var a = order[0]
					var b = order[1]
					var ctx2 = [a,R-v,2,int(b>=17),int(b<=8)]
					var probs = policy(k,other,next_view,-lead,ctx2)
					var group_key = (r+1)*25+a
					if not groups.has(group_key):
						groups[group_key] = {}
						for z in left:
							groups[group_key][z] = [0.0,0.0,0.0]
					for j in range(other.size()):
						for i in range(left.size()):
							var z = left[i]
							var margin = lead+a*judge(z,other[j])+b*judge(left[1-i],other[1-j])
							add_row(groups[group_key][z],terminal(margin),w*probs[j]/(2.0*ws.size()))
							N += 1
					await checkpoint(tree)
				if at%8==0:
					await checkpoint(tree)
			for group in groups.values():
				var best_row = null
				for row in group.values():
					if best_row==null or utility(row)>utility(best_row) or (utility(row)==utility(best_row) and row[2]>best_row[2]):
						best_row = row
				add_row(rows[c],best_row,1.0)
		N = int(N/n)
	else:
		var cap = maxi(1,int(trials))
		for trial in range(cap):
			await checkpoint(tree)
			if trial>=16 and ms>0 and active_usec>=ms*1000:
				break
			var at = mini(cdf.bsearch(rng.randf()*cdf.back()),atoms.size()-1)
			var atom = atoms[at]
			var h = atom[0]
			var k = atom[1]
			var x = atom[2]
			var future = vals(ws[rng.randi_range(0,ws.size()-1)])
			shuffle_private(future)
			var shared = []
			for p in future:
				shared.append([rng.randf(),rng.randf()])
			var contexts = []
			var pool = R-v
			var hh = H
			var ll = L
			for j in range(future.size()):
				var p = future[j]
				var m = future.size()-j
				hh = H*(m-1)/float(n-1)
				ll = L*(m-1)/float(n-1)
				contexts.append([p,pool,m,hh,ll])
				pool -= p
			for c in hand:
				var r = judge(c,x)
				var lead = d+r*v
				var mine = without(hand,c)
				var other = without(h,x)
				var myq = update(presence,c,r)
				var their = update(views[atom[3]],x,-r)
				for j in range(contexts.size()):
					var context_j = contexts[j]
					var p = context_j[0]
					var m = context_j[2]
					var a = shared[j][0]
					var b = shared[j][1]
					var model = 9 if m>2 and a<0.70 else (5 if m>2 else 7)
					var ticket = a/0.70 if m>2 and a<0.70 else ((a-0.70)/0.30 if m>2 else a)
					var z = pick(mine,policy(model,mine,myq,lead,context_j),ticket)
					var y = pick(other,policy(k,other,their,-lead,context_j),b)
					r = judge(z,y)
					lead += p*r
					mine = without(mine,z)
					other = without(other,y)
					myq = update(myq,z,r)
					their = update(their,y,-r)
					await checkpoint(tree)
				add_row(rows[c],terminal(lead),1.0)
			N += 1
		for row in rows.values():
			for j in range(3):
				row[j] /= N
	var secure = []
	var nonloss = {}
	for c in hand:
		var win_all = true
		var tie_all = true
		for x in ALL:
			if now[x]<=0:
				continue
			var lead = d+judge(c,x)*v
			if lead<=R-v:
				win_all = false
			if lead<R-v:
				tie_all = false
		if win_all:
			secure.append(c)
		nonloss[c] = tie_all
	var eligible = hand if secure.is_empty() else secure
	var best = -1.0
	for c in eligible:
		best = maxf(best,utility(rows[c]))
	var tol = 0.0 if not secure.is_empty() or n<=3 else minf(0.025,0.32/sqrt(float(N)))
	var near = []
	for c in eligible:
		if best-utility(rows[c])<=tol+1e-10:
			near.append(c)
	if not secure.is_empty() or tol==0 or abs(d)>R:
		var peak = -1000.0
		for c in near:
			peak = maxf(peak,rows[c][2])
		var same = []
		for c in near:
			if rows[c][2]>=peak-1e-8:
				same.append(c)
		near = same
	var mix = []
	for c in near:
		mix.append(exp((utility(rows[c])-best)/maxf(0.001,tol)))
	mix = norm(mix)
	var chosen = pick(near,mix,rng.randf())
	var report = {}
	var presence_dict = {}
	var use_dict = {}
	for x in ALL:
		presence_dict[str(x)] = presence[x]
		use_dict[str(x)] = now[x]
	for c in hand:
		var win = 0.0
		for x in ALL:
			if judge(c,x)>0:
				win += now[x]
		var idx = near.find(c)
		var row = rows[c]
		report[str(c)] = {"forced_win":c in secure,"guaranteed_nonloss":nonloss[c],
			"win":win,"draw":now[c],"final_win":row[0],"final_draw":row[1],
			"margin":row[2],"utility":utility(row),"trials":N,"select":mix[idx] if idx>=0 else 0.0}
	var win_if = []
	var loss_if = []
	for r in [1,0,-1]:
		win_if.append(d+r*v>R-v)
		loss_if.append(d+r*v<-(R-v))
	await checkpoint(tree)
	return {"card":chosen,"chosen_utility":utility(rows[chosen]),"best_utility":best,
		"eligible":near,"remaining_to_draw":maxi(0,-d),"D":d,"R":R,"V":v,"locked":abs(d)>R,
		"win_if":win_if,"loss_if":loss_if,"HML":st,"hands":views.size(),"worlds":ws.size(),
		"presence":presence_dict,"use":use_dict,"models":models,"candidates":report,
		"reason":"guaranteed, then margin" if not secure.is_empty() else ("enumerated expected utility" if n<=3 else "sampled utility within tolerance"),
		"tolerance":tol,"ms":active_usec/1000.0}
