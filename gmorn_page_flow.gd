extends RefCounted
## Flat pages with an optional asynchronous leave animation.
const Life := preload("gmorn_state_life.gd")
signal entering(previous: StringName, current: StringName)
var current: StringName = &""
var busy := false
var _life := Life.new()

func accepts(source: StringName) -> bool:
	return _life.valid and not busy and current == source

func cancel() -> void:
	_life.valid = false
	busy = false

func open(target: StringName, enter: Callable) -> void:
	cancel()
	_life = Life.new()
	var visit := _life
	var previous := current
	current = target
	entering.emit(previous, target)
	if visit.valid and enter.is_valid():
		enter.call()

func change(target: StringName, leave: Callable, enter: Callable) -> void:
	if not accepts(current) or not leave.is_valid() or not enter.is_valid():
		return
	var visit := _life
	busy = true
	await leave.call()
	if not visit.valid:
		return
	busy = false
	if enter.is_valid():
		open(target, enter)
