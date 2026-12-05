class_name Story
extends RefCounted

## Разбор файлов сценария (.story) в структуру, которую играет движок.
##
## Формат намеренно похож на киносценарий, чтобы сценарий можно было править
## в блокноте, не зная программирования. Полный справочник — docs/STORY_FORMAT.md
##
## На выходе: { "имя_сцены": [ {op: "...", ...}, ... ] }

const POSITIONS := ["left", "center", "right", "far_left", "far_right"]


static func parse_dir(dir_path: String) -> Dictionary:
	var scenes := {}
	var dir := DirAccess.open(dir_path)
	if dir == null:
		push_error("Не открыть папку сценария: %s" % dir_path)
		return scenes
	for file_name in dir.get_files():
		if file_name.get_extension() != "story":
			continue
		for key in parse_file(dir_path.path_join(file_name)):
			if scenes.has(key):
				push_error("Сцена «%s» объявлена дважды" % key)
			scenes[key] = scenes.get(key, [])
			scenes[key] = parse_file(dir_path.path_join(file_name))[key]
	return scenes


static func parse_file(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Не открыть сценарий: %s" % path)
		return {}
	return parse(file.get_as_text(), path.get_file())


static func parse(text: String, source: String = "?") -> Dictionary:
	var scenes := {}
	var current: Array = []
	var mode := ""          # "", "choice", "qte"
	var pending := {}       # собираемый блок choice/qte
	var line_no := 0

	for raw_line in text.split("\n"):
		line_no += 1
		var line := raw_line.strip_edges()
		if line.is_empty():
			continue

		# Объявление сцены: «# scene: имя». Остальные # — комментарии.
		if line.begins_with("#"):
			var body := line.substr(1).strip_edges()
			if body.begins_with("scene:"):
				var name := body.substr(6).strip_edges()
				current = []
				scenes[name] = current
				mode = ""
			continue

		var where := "%s:%d" % [source, line_no]

		# --- внутри блока choice ---
		if mode == "choice":
			if line == "end":
				current.append(pending)
				pending = {}
				mode = ""
			elif line.begins_with(">"):
				var option := _parse_option(line.substr(1).strip_edges(), where)
				if not option.is_empty():
					pending["options"].append(option)
			else:
				push_error("%s: внутри choice ожидается «>» или «end»" % where)
			continue

		# --- внутри блока qte ---
		if mode == "qte":
			if line == "end":
				current.append(pending)
				pending = {}
				mode = ""
			else:
				_parse_qte_param(pending, line, where)
			continue

		# --- реплика: «имя: текст» ---
		var colon := line.find(":")
		if colon > 0 and not line.substr(0, colon).contains(" "):
			var who := line.substr(0, colon).strip_edges().to_lower()
			var said := line.substr(colon + 1).strip_edges()
			if who == "think":
				current.append({op = "think", text = said})
			elif who == "narrator":
				current.append({op = "narrate", text = said})
			else:
				current.append({op = "say", who = who, text = said})
			continue

		# --- команды ---
		var parts := line.split(" ", false)
		var op: String = parts[0].to_lower()
		var args: Array = Array(parts).slice(1)

		match op:
			"bg":
				current.append({
					op = "bg",
					name = args[0] if args.size() > 0 else "",
					fade = _arg_after(args, "fade", 0.6),
				})
			"show":
				current.append({
					op = "show",
					who = args[0].to_lower() if args.size() > 0 else "",
					emotion = args[1].to_lower() if args.size() > 1 else "neutral",
					pos = args[2].to_lower() if args.size() > 2 else "center",
				})
			"hide":
				current.append({op = "hide", who = args[0].to_lower() if args.size() > 0 else ""})
			"music":
				current.append({
					op = "music",
					name = args[0] if args.size() > 0 else "",
					fade = _arg_after(args, "fade", 1.5),
				})
			"sfx":
				current.append({op = "sfx", name = args[0] if args.size() > 0 else ""})
			"wait":
				current.append({op = "wait", secs = float(args[0]) if args.size() > 0 else 1.0})
			"jump":
				current.append({op = "jump", target = args[0] if args.size() > 0 else ""})
			"title":
				current.append({op = "title", text = _unquote(line.substr(5).strip_edges())})
			"shake":
				current.append({op = "shake", power = float(args[0]) if args.size() > 0 else 0.4})
			"flash":
				current.append({op = "flash", secs = float(args[0]) if args.size() > 0 else 0.2})
			"set":
				var assignment := _parse_set(args, where)
				if not assignment.is_empty():
					current.append(assignment)
			"reveal":
				# Переключатель главного обмана: мысли начинают
				# отображаться как произнесённые вслух реплики.
				current.append({op = "reveal", on = args.size() == 0 or args[0] != "off"})
			"choice":
				pending = {op = "choice", options = []}
				mode = "choice"
			"qte":
				pending = {
					op = "qte",
					kind = args[0].to_lower() if args.size() > 0 else "timing",
					prompt = "",
					success = "",
					fail = "",
					success_sets = [],
					fail_sets = [],
				}
				mode = "qte"
			_:
				push_error("%s: неизвестная команда «%s»" % [where, op])

	if mode != "":
		push_error("%s: блок «%s» не закрыт словом end" % [source, mode])

	return scenes


## Разбор строки варианта выбора:
##   "Соврать" -> ch01_lie | set trust -1
##   [молчать] -> ch01_silence
static func _parse_option(body: String, where: String) -> Dictionary:
	var effects: Array = []
	var arrow_part := body

	var bar := body.find("|")
	if bar >= 0:
		arrow_part = body.substr(0, bar).strip_edges()
		for chunk in body.substr(bar + 1).split(",", false):
			var words := Array(chunk.strip_edges().split(" ", false))
			if words.size() > 0 and String(words[0]).to_lower() == "set":
				var assignment := _parse_set(words.slice(1), where)
				if not assignment.is_empty():
					effects.append(assignment)

	var arrow := arrow_part.find("->")
	if arrow < 0:
		push_error("%s: в варианте выбора нет «-> сцена»" % where)
		return {}

	return {
		label = _unquote(arrow_part.substr(0, arrow).strip_edges()),
		target = arrow_part.substr(arrow + 2).strip_edges(),
		effects = effects,
	}


static func _parse_qte_param(block: Dictionary, line: String, where: String) -> void:
	var parts := line.split(" ", false)
	var key: String = parts[0].to_lower()
	var rest := line.substr(parts[0].length()).strip_edges()

	match key:
		"prompt":
			block["prompt"] = _unquote(rest)
		"key":
			block["key"] = rest.to_upper()
		"success", "fail":
			var arrow := rest.find("->")
			if arrow < 0:
				push_error("%s: в «%s» нет «-> сцена»" % [where, key])
				return
			var tail := rest.substr(arrow + 2).strip_edges()
			var effects: Array = []
			var bar := tail.find("|")
			if bar >= 0:
				for chunk in tail.substr(bar + 1).split(",", false):
					var words := Array(chunk.strip_edges().split(" ", false))
					if words.size() > 0 and String(words[0]).to_lower() == "set":
						var assignment := _parse_set(words.slice(1), where)
						if not assignment.is_empty():
							effects.append(assignment)
				tail = tail.substr(0, bar).strip_edges()
			block[key] = tail
			block[key + "_sets"] = effects
		_:
			# Числовые настройки конкретного типа: window, presses, hold и т.п.
			block[key] = float(rest) if rest.is_valid_float() else rest


## «trust +2» / «guilt = 0» -> {op: "set", key: ..., delta/value: ...}
static func _parse_set(words: Array, where: String) -> Dictionary:
	if words.size() < 2:
		push_error("%s: у set не хватает аргументов" % where)
		return {}
	var key := String(words[0]).to_lower()
	var value := String(words[1])
	if value == "=" and words.size() > 2:
		return {op = "set", key = key, value = float(words[2])}
	if not value.is_valid_float():
		push_error("%s: «%s» не число" % [where, value])
		return {}
	return {op = "set", key = key, delta = float(value)}


static func _arg_after(args: Array, keyword: String, fallback: float) -> float:
	var index := args.find(keyword)
	if index >= 0 and index + 1 < args.size():
		var value := String(args[index + 1])
		if value.is_valid_float():
			return float(value)
	return fallback


static func _unquote(text: String) -> String:
	if text.length() >= 2 and text.begins_with("\"") and text.ends_with("\""):
		return text.substr(1, text.length() - 2)
	return text
