class_name Commentary
extends RefCounted
## Event-driven match commentary with original lines (written for FOOTBALL 27;
## no real commentator's words or voice). say(event, ctx) picks a line for
## the event, fills {player} {team} {opp} {score} {minute} {keeper} {other},
## and returns "" when it should stay quiet. Anti-repetition: a line is not
## reused until most of its bank has been heard, and no two consecutive lines
## share an opening. Pacing: low-priority events need a gap since the last
## line; high-priority events (goals, cards, results) always speak.
## Pure logic: no scene-tree or autoload references (unit-tested).

const PRIORITY := {"goal": 3, "own_goal": 3, "red": 3, "penalty": 3, "full_time_win": 3, "full_time_draw": 3, "half_time": 3,
	"kick_off": 2, "second_half": 2, "yellow": 2, "save": 2, "woodwork": 2, "miss": 1, "shot": 1, "foul": 1,
	"offside": 1, "corner": 1, "substitution": 2, "tackle": 0, "long_pass": 0, "possession": 0, "late": 1, "added_time": 2,
	"replay": 1, "equaliser": 3, "lead_change": 3, "shootout": 3, "shootout_goal": 3, "shootout_miss": 3, "shootout_win": 3}
## Seconds of silence a priority needs since the previous line.
const GAP := [7.0, 3.5, 1.5, 0.0]

const LINES := {
	"shootout": ["So it comes down to penalties. {team} will go first.", "Nothing to separate them — a shoot-out decides it, {team} to start.",
		"Kicks from the penalty mark, then. {team} step up first.", "It's penalties! {team} have the first kick."],
	"shootout_goal": ["{player} scores. Cool as you like.", "And {player} sends the keeper the wrong way.", "{player} buries it.",
		"Confidently struck by {player}.", "{player} makes no mistake from the spot.", "Low and hard from {player} — in."],
	"shootout_miss": ["{player} misses! A huge moment.", "Kept out! {player} can't believe it.", "{player} doesn't find the target!",
		"Oh, {player}! That's a big miss.", "Denied! The keeper stops {player}."],
	"shootout_win": ["{team} win the shoot-out! What drama!", "And that's it — {team} are through on penalties!",
		"{team} hold their nerve and win it on penalties!"],
	"kick_off": ["And we're under way here.", "The referee blows, and {team} get us started.", "Here we go — {team} kick off.",
		"Everything is set, and the ball is rolling.", "We are off and running.", "A big occasion, and it starts now."],
	"second_half": ["The second half is under way.", "Back out for the second period — {team} restart.", "Forty-five minutes to settle it. Here we go again.",
		"The players are back, and the ball is moving."],
	"goal": ["GOAL! {player} scores for {team}!", "It's in! {player} finds the net — {score}.", "{player}! What a finish! {team} celebrate!",
		"There it is — {player} makes no mistake. {score}.", "Into the back of the net! {player} for {team}!", "{player} strikes, and the place erupts!",
		"Goal for {team}! {player} with the finish.", "And {player} puts it away! {score} in the {minute}th minute."],
	"equaliser": ["{player} levels it! We're all square at {score}!", "The equaliser! {player} brings {team} back level.",
		"Level again! {player} for {team} — {score}."],
	"lead_change": ["And {team} are in front now! {player} — {score}!", "What a turnaround! {player} puts {team} ahead.",
		"{player} completes the comeback for {team}!"],
	"own_goal": ["Oh dear — it's gone in off {player}. An own goal, {score}.", "A cruel deflection off {player}, and {team} are gifted a goal.",
		"Own goal! {player} will want to forget that one."],
	"shot": ["{player} lets fly!", "{player} goes for goal!", "A shot from {player}...", "{player} pulls the trigger.", "Here's {player} — shoots!",
		"{player} has a go from there."],
	"save": ["Saved! Good hands from {keeper}.", "{keeper} gets down well to keep that out.", "What a stop by {keeper}!",
		"{keeper} is equal to it.", "Brilliant reflexes from {keeper}.", "Denied — {keeper} stands tall.", "{keeper} smothers it."],
	"miss": ["Wide of the target from {player}.", "{player} will be disappointed with that — off target.", "Just past the post!",
		"Over the bar. {player} had time to pick a spot there.", "So close for {team}!", "{player} drags it wide."],
	"woodwork": ["Off the woodwork! {player} so close!", "It rattles the frame of the goal!", "The post saves {opp}!",
		"Inches away — that one smacked the woodwork."],
	"foul": ["Free kick. {player} arrives a moment too late.", "The whistle goes — a foul by {player}.", "{player} is penalised there.",
		"That's a foul, and the referee has seen it.", "Clumsy from {player}."],
	"yellow": ["Yellow card for {player}.", "{player} goes into the book.", "The referee reaches for a yellow — {player} is cautioned.",
		"That's a booking for {player}. No complaints there."],
	"red": ["RED CARD! {player} is sent off!", "{player} sees red, and {team} are down to ten.",
		"A straight red for {player}. That changes everything."],
	"penalty": ["PENALTY! The referee points to the spot!", "It's a penalty to {team}!", "Spot kick! A huge moment here."],
	"offside": ["The flag is up — {player} is offside.", "Offside against {player}.", "{player} timed that run a fraction too early.",
		"Flagged offside. Tight call."],
	"corner": ["Corner to {team}.", "{team} win a corner.", "It's behind for a corner kick.", "A set piece for {team} — corner."],
	"substitution": ["A change for {team}: {other} comes on for {player}.", "{player} makes way for {other}.",
		"{team} freshen things up — on comes {other}.", "Substitution: {other} replaces {player}."],
	"tackle": ["Strong challenge from {player}.", "Well won by {player}.", "{player} nicks it away cleanly.", "Good defending from {player}.",
		"Timed to perfection by {player}."],
	"long_pass": ["{player} switches the play.", "A raking ball from {player}.", "{player} goes long.", "Lovely range of passing from {player}."],
	"possession": ["{team} are keeping the ball well.", "Patient build-up from {team}.", "{team} probing, looking for an opening.",
		"Neat and tidy from {team} in possession.", "{team} moving it side to side."],
	"late": ["We're into the final minutes.", "Time is running out for {team}.", "The clock is ticking down now.", "Not long left here."],
	"added_time": ["There will be at least {other} of added time.", "The fourth official signals {other} to be added."],
	"replay": ["Let's have another look at that.", "Here it is again.", "Watch this once more.", "Take a look at the replay."],
	"half_time": ["The referee blows for half-time. {score}.", "That's the break — {score}.", "Half-time, and it's {score}."],
	"full_time_win": ["It's all over! {team} win it — {score}.", "Full-time: {team} take the points. {score}.",
		"The final whistle goes, and {team} are celebrating. {score}."],
	"full_time_draw": ["Full-time, and the points are shared. {score}.", "It finishes level — {score}.", "Honours even at the final whistle: {score}."],
}

var rng := RandomNumberGenerator.new()
var last_time := -99.0
var last_line := ""
## event -> Array of recently used line indices.
var _used := {}


func _init(seed_value := 0) -> void:
	if seed_value != 0:
		rng.seed = seed_value
	else:
		rng.randomize()


## Returns the line to say for `event` at time `t`, or "" to stay quiet.
func say(event: String, t: float, ctx := {}) -> String:
	var bank: Array = LINES.get(event, [])
	if bank.is_empty():
		return ""
	var pr: int = PRIORITY.get(event, 0)
	if t - last_time < GAP[pr]:
		return ""
	if pr == 0 and rng.randf() > 0.55:
		return ""   # incidental events are only voiced sometimes
	var idx := _pick(event, bank)
	var line := _fill(str(bank[idx]), ctx)
	last_time = t
	last_line = line
	return line


func _pick(event: String, bank: Array) -> int:
	var used: Array = _used.get(event, [])
	var memory := maxi(1, bank.size() - 2)   # most of the bank before a repeat
	var choices := []
	for i in bank.size():
		if i in used:
			continue
		var first := str(bank[i]).split(" ")[0]
		if last_line != "" and last_line.split(" ")[0] == first and bank.size() > 2:
			continue
		choices.append(i)
	if choices.is_empty():
		for i in bank.size():
			if not i in used:
				choices.append(i)
	if choices.is_empty():
		choices = range(bank.size())
	var idx: int = choices[rng.randi() % choices.size()]
	used.append(idx)
	while used.size() > memory:
		used.pop_front()
	_used[event] = used
	return idx


static func _fill(line: String, ctx: Dictionary) -> String:
	var out := line
	for k in ["player", "team", "opp", "score", "minute", "keeper", "other"]:
		out = out.replace("{" + k + "}", str(ctx.get(k, "")))
	return out
