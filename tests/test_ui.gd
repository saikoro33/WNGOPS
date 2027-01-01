extends SceneTree
const Table = preload("res://Table.tscn")

func _initialize():
	call_deferred("run_test")

func fail(message):
	push_error(message)
	quit(1)

func run_test():
	var table = Table.instantiate()
	root.add_child(table)
	table.config["seed"] = 1984
	table.config["trials"] = 16
	table.config["ms"] = 0
	table.config["legacy"] = false
	table.legacy = false
	if table.bgm.playing or not table.bgm.stream.loop or table.bgm.stream.loop_offset != 0.0:
		fail("BGM must be silent on title and configured to loop from the beginning")
		return
	if absf(table.bgm.stream.get_length()-60.009208)>0.1:
		fail("Supplied BGM length mismatch")
		return
	# The match-start UI is now a single button; the old HML action does nothing.
	table.activate("start_hml")
	if table.screen!=0 or table.game!=null or table.bgm.playing:
		fail("Removed mode must not launch a game")
		return
	for attempt in range(2):
		table.activate("start" if attempt==0 else "again")
		await process_frame
		if table.screen!=1 or not table.bgm.playing:
			fail("BGM must start when a match starts or is replayed")
			return
		for c in range(1,10):
			table.activate(str(c))
			while table.thinking or table.paused_input or table.pending!=0:
				await process_frame
			if table.game.plays.size()!=c:
				fail("UI round progression")
				return
			if c<9 and not table.bgm.playing:
				fail("BGM must continue during a match")
				return
		if table.screen!=2 or table.game.cpu.size()!=9 or table.bgm.playing:
			fail("Result must reveal all nine CPU cards and stop BGM")
			return
	table.activate("home")
	if table.screen!=0 or table.bgm.playing:
		fail("Return to silent title")
		return
	print("PASS: single-mode UI, BGM start/loop configuration/stop, rematch and result")
	quit()
