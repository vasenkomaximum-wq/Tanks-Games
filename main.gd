extends Node3D

const T := {
"en":["PLAY","Difficulty","Easy","Medium","Hard","Level","VICTORY","DEFEAT","Menu","Next","Again","FIRE","Models: simple built-in"],
"ru":["ИГРАТЬ","Сложность","Лёгкая","Средняя","Сложная","Уровень","ПОБЕДА","ПОРАЖЕНИЕ","Меню","Дальше","Заново","ОГОНЬ","Модели: простые встроенные"],
"uk":["ГРАТИ","Складність","Легка","Середня","Важка","Рівень","ПЕРЕМОГА","ПОРАЗКА","Меню","Далі","Знову","ВОГОНЬ","Моделі: прості вбудовані"]}

class Tank extends Node3D:
	var hp := 100.0
	var max_hp := 100.0
	var speed := 0.0
	var reload := 0.0
	var turret := Node3D.new()
	var pads := []
	var wheels := []
	var wander := Vector3.ZERO
	var phase := [0.0, 0.0]

var lang := "ru"
var diff := 1
var unlocked := 1
var level := 1
var playing := false
var world: Node3D
var ui := CanvasLayer.new()
var cam := Camera3D.new()
var hud: Control
var player: Tank
var enemies := []
var shells := []
var rocks := []
var joy_id := -1
var aim_id := -1
var joy_start := Vector2.ZERO
var joy := Vector2.ZERO
var aim := 0.0
var firing := {}

func _ready():
	var cfg := ConfigFile.new()
	if cfg.load("user://save.cfg") == OK:
		lang = cfg.get_value("s", "lang", "ru")
		diff = cfg.get_value("s", "diff", 1)
		unlocked = cfg.get_value("s", "unlocked", 1)
	add_child(ui)
	add_child(cam)
	cam.far = 300
	menu()

func save():
	var cfg := ConfigFile.new()
	cfg.set_value("s", "lang", lang)
	cfg.set_value("s", "diff", diff)
	cfg.set_value("s", "unlocked", unlocked)
	cfg.save("user://save.cfg")

func tr_(i: int) -> String:
	return T[lang][i]

func clear_ui():
	for c in ui.get_children():
		c.queue_free()

func column() -> VBoxContainer:
	var c := CenterContainer.new()
	ui.add_child(c)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	c.add_child(v)
	return v

func label(parent: Node, text: String, size := 32) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	parent.add_child(l)
	return l

func button(parent: Node, text: String, action: Callable):
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(110, 70)
	b.add_theme_font_size_override("font_size", 30)
	b.pressed.connect(action)
	parent.add_child(b)

func menu():
	playing = false
	clear_ui()
	build_world()
	cam.position = Vector3(6, 5, 9)
	cam.look_at(Vector3(0, 1, 0))
	var v := column()
	label(v, "TANKS", 72)
	button(v, tr_(0), levels)
	button(v, tr_(1) + ": " + tr_(2 + diff), func():
		diff = (diff + 1) % 3
		save()
		menu())
	button(v, {"en": "English", "ru": "Русский", "uk": "Українська"}[lang], func():
		var keys := T.keys()
		lang = keys[(keys.find(lang) + 1) % 3]
		save()
		menu())
	var credit := label(ui, tr_(12), 16)
	credit.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 16)
	credit.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	credit.grow_vertical = Control.GROW_DIRECTION_BEGIN

func levels():
	clear_ui()
	var v := column()
	label(v, tr_(5), 48)
	var grid := GridContainer.new()
	grid.columns = 5
	v.add_child(grid)
	for i in range(1, 11):
		button(grid, str(i) if i <= unlocked else "🔒", func():
			if i <= unlocked:
				start(i))
	button(v, tr_(8), menu)

func mesh(parent: Node, m: Mesh, pos: Vector3, color: Color) -> MeshInstance3D:
	var n := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.8
	m.material = mat
	n.mesh = m
	n.position = pos
	parent.add_child(n)
	return n

func box(parent: Node, size: Vector3, pos: Vector3, color: Color) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return mesh(parent, m, pos, color)

func cyl(parent: Node, r: float, h: float, pos: Vector3, color: Color) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = r
	m.bottom_radius = r
	m.height = h
	m.radial_segments = 12
	return mesh(parent, m, pos, color)

func make_tank(color: Color, hp: float, pos: Vector3) -> Tank:
	var t := Tank.new()
	world.add_child(t)
	t.position = pos
	t.hp = hp
	t.max_hp = hp
	box(t, Vector3(1.8, 0.6, 3.2), Vector3(0, 0.85, 0), color)
	for side in [-1.0, 1.0]:
		box(t, Vector3(0.5, 0.45, 3.2), Vector3(side * 1.1, 0.45, 0), Color(0.08, 0.08, 0.08))
		for i in 5:
			var w := cyl(t, 0.32, 0.56, Vector3(side * 1.12, 0.45, -1.3 + i * 0.65), color.darkened(0.3))
			w.rotation.z = PI / 2
			box(w, Vector3(0.45, 0.04, 0.08), Vector3(0, -side * 0.29, 0), Color.BLACK)
			t.wheels.append([w, side])
		for i in 14:
			t.pads.append([box(t, Vector3(0.56, 0.08, 0.14), Vector3(side * 1.1, 0.8, 0), Color(0.22, 0.2, 0.18)), side, i])
	t.add_child(t.turret)
	t.turret.position.y = 1.4
	cyl(t.turret, 0.75, 0.55, Vector3.ZERO, color.lightened(0.08))
	cyl(t.turret, 0.25, 0.2, Vector3(0.25, 0.35, 0.2), color.darkened(0.2))
	var gun := cyl(t.turret, 0.11, 2.2, Vector3(0, 0, -1.6), color.darkened(0.15))
	gun.rotation.x = PI / 2
	return t

func build_world():
	if world:
		world.free()
	world = Node3D.new()
	add_child(world)
	enemies.clear()
	shells.clear()
	rocks.clear()
	var theme := (level - 1) % 3
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.shadow_enabled = true
	world.add_child(sun)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.55, 0.7, 0.85)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.6, 0.65)
	we.environment = env
	world.add_child(we)
	box(world, Vector3(90, 1, 90), Vector3(0, -0.5, 0), [Color(0.28, 0.42, 0.2), Color(0.76, 0.64, 0.4), Color(0.35, 0.35, 0.37)][theme])
	seed(level * 77)
	for i in 14 + level:
		var p := Vector3(randf_range(-38, 38), 0, randf_range(-30, 26))
		if p.length() < 9:
			continue
		var r := randf_range(1.2, 2.5)
		if theme == 2:
			box(world, Vector3(r * 1.5, r * 2, r * 1.5), p + Vector3(0, r, 0), Color(0.6, 0.45, 0.38))
			box(world, Vector3(r * 1.7, 0.3, r * 1.7), p + Vector3(0, r * 2, 0), Color(0.3, 0.2, 0.2))
		else:
			var s := SphereMesh.new()
			s.radius = r
			s.height = r * 1.6
			s.radial_segments = 9
			s.rings = 5
			mesh(world, s, p, Color(0.45, 0.43, 0.4))
		rocks.append([p, r])
	randomize()

func start(n: int):
	level = n
	clear_ui()
	build_world()
	player = make_tank(Color(0.33, 0.42, 0.22), 220.0, Vector3(0, 0, 34))
	aim = 0.0
	joy_id = -1
	aim_id = -1
	joy = Vector2.ZERO
	firing.clear()
	var count := 1 + int(n / 2.0) if n < 10 else 4
	for i in count:
		var boss := n == 10 and i == 0
		var e := make_tank(Color(0.25, 0.1, 0.1) if boss else Color(0.55, 0.3, 0.2), 450.0 if boss else 60.0 + n * 8, Vector3(-30 + i * 60.0 / max(count - 1, 1), 0, -36))
		e.rotation.y = PI
		e.reload = 2.0 + i * 0.4
		e.wander = e.position
		if boss:
			e.scale = Vector3.ONE * 1.4
		enemies.append(e)
	hud = Control.new()
	ui.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.draw.connect(draw_hud)
	playing = true

func fire_pos() -> Vector2:
	return get_viewport().get_visible_rect().size - Vector2(170, 170)

func _input(e):
	if not playing:
		return
	var size := get_viewport().get_visible_rect().size
	if e is InputEventScreenTouch:
		if e.pressed:
			if e.position.x > size.x - 120 and e.position.y < 100:
				menu.call_deferred()
			elif e.position.distance_to(fire_pos()) < 110:
				firing[e.index] = true
			elif e.position.x < size.x / 2:
				joy_id = e.index
				joy_start = e.position
			else:
				aim_id = e.index
		else:
			firing.erase(e.index)
			if e.index == joy_id:
				joy_id = -1
				joy = Vector2.ZERO
			if e.index == aim_id:
				aim_id = -1
	elif e is InputEventScreenDrag:
		if e.index == joy_id:
			joy = ((e.position - joy_start) / 100.0).limit_length(1)
		elif e.index == aim_id:
			aim -= e.relative.x * 0.006

func draw_hud():
	var f := ThemeDB.fallback_font
	var size := hud.size
	hud.draw_string(f, Vector2(30, 45), "%s %d   HP %d" % [tr_(5), level, max(player.hp, 0)], HORIZONTAL_ALIGNMENT_LEFT, -1, 30)
	hud.draw_string(f, Vector2(size.x - 110, 45), tr_(8), HORIZONTAL_ALIGNMENT_LEFT, -1, 28)
	var base := joy_start if joy_id >= 0 else Vector2(170, size.y - 170)
	hud.draw_circle(base, 100, Color(1, 1, 1, 0.15))
	hud.draw_circle(base + joy * 70, 40, Color(1, 1, 1, 0.45))
	hud.draw_circle(fire_pos(), 90, Color(0.9, 0.2, 0.1, 0.7 if player.reload <= 0 else 0.25))
	hud.draw_string(f, fire_pos() + Vector2(-90, 10), tr_(11), HORIZONTAL_ALIGNMENT_CENTER, 180, 30)
	for e in enemies:
		var p: Vector3 = e.position + Vector3(0, 3, 0)
		if not cam.is_position_behind(p):
			var s := cam.unproject_position(p) - Vector2(40, 0)
			hud.draw_rect(Rect2(s, Vector2(80, 8)), Color.BLACK)
			hud.draw_rect(Rect2(s, Vector2(80 * e.hp / e.max_hp, 8)), Color.RED)

func drive(t: Tank, throttle: float, turn: float, top: float, delta: float):
	t.speed = move_toward(t.speed, throttle * top, delta * 7)
	t.rotation.y -= turn * 1.7 * delta
	var p := t.position - t.basis.z.normalized() * t.speed * delta
	for r in rocks:
		var d: Vector3 = p - r[0]
		var m: float = r[1] + 1.4
		if d.length() < m:
			p = r[0] + d.normalized() * m
	for o in enemies + [player]:
		if o != t and p.distance_to(o.position) < 2.8:
			p = o.position + (p - o.position).normalized() * 2.8
	p.x = clamp(p.x, -43, 43)
	p.z = clamp(p.z, -43, 43)
	t.position = p
	for i in 2:
		t.phase[i] += (t.speed + (turn if i == 0 else -turn) * 2.0) * delta
	for w in t.wheels:
		w[0].rotation.x = -t.phase[0 if w[1] < 0 else 1] / 0.32
	for q in t.pads:
		var s := fposmod(t.phase[0 if q[1] < 0 else 1] + q[2] * 6.4 / 14, 6.4)
		q[0].position.z = 1.6 - s if s < 3.2 else s - 4.8
		q[0].position.y = 0.8 if s < 3.2 else 0.08
	t.reload -= delta

func shoot(t: Tank, dmg: float, cooldown: float, spread: float):
	if t.reload > 0:
		return
	t.reload = cooldown
	var yaw := t.rotation.y + t.turret.rotation.y
	var muzzle := t.turret.global_position + Vector3(-sin(yaw), 0, -cos(yaw)) * 2.8 * t.scale.x
	yaw += randf_range(-spread, spread)
	var s := box(world, Vector3(0.2, 0.2, 0.7), muzzle, Color(1, 0.85, 0.2))
	s.rotation.y = yaw
	shells.append([s, Vector3(-sin(yaw), 0, -cos(yaw)) * 45, t == player, dmg, 2.0])
	boom(muzzle, 0.5)

func boom(pos: Vector3, r: float):
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2
	var n := mesh(world, m, pos, Color(1, 0.55, 0.1))
	n.scale = Vector3.ONE * 0.2
	var tw := n.create_tween()
	tw.tween_property(n, "scale", Vector3.ONE * 1.5, 0.25)
	tw.tween_callback(n.queue_free)

func blocked(a: Vector3, b: Vector3) -> bool:
	for r in rocks:
		var c := Geometry3D.get_closest_point_to_segment(r[0], Vector3(a.x, 0, a.z), Vector3(b.x, 0, b.z))
		if c.distance_to(r[0]) < r[1]:
			return true
	return false

func think(e: Tank, delta: float):
	var to := player.position - e.position
	var sees := to.length() < 55 and not blocked(e.position, player.position)
	var goal := e.wander
	if sees or level > 5:
		goal = player.position
	elif e.position.distance_to(e.wander) < 4:
		e.wander = Vector3(randf_range(-35, 35), 0, randf_range(-35, 35))
	if diff > 0 and e.hp < e.max_hp * 0.35 and not rocks.is_empty():
		var best: Array = rocks[0]
		for r in rocks:
			if e.position.distance_to(r[0]) < e.position.distance_to(best[0]):
				best = r
		goal = best[0] + (best[0] - player.position).normalized() * (best[1] + 2.0)
	var dir := (goal - e.position).normalized()
	for r in rocks:
		var away: Vector3 = e.position - r[0]
		var gap: float = away.length() - r[1]
		if gap < 4:
			dir += away.normalized() * (4 - gap) * 0.4
	var err := angle_difference(e.rotation.y, atan2(-dir.x, -dir.z))
	var go := 1.0 if e.position.distance_to(goal) > (14.0 if goal == player.position and sees else 2.0) else 0.0
	drive(e, go * max(cos(err), 0.25), clamp(-err * 2, -1, 1), 3.0 + diff, delta)
	var target := player.position
	if diff > 0:
		target -= player.basis.z * player.speed * (to.length() / 45.0)
	var want := target - e.position
	var yaw := atan2(-want.x, -want.z) if sees else e.rotation.y
	e.turret.rotation.y = rotate_toward(e.turret.rotation.y, yaw - e.rotation.y, delta * (0.8 + diff * 0.6))
	if sees and abs(angle_difference(e.rotation.y + e.turret.rotation.y, yaw)) < 0.1:
		shoot(e, 12.0 + diff * 6, 4.0 - diff * 0.8, 0.09 - diff * 0.035)

func _process(delta):
	if not playing:
		return
	drive(player, -joy.y, joy.x, 8.0, delta)
	player.turret.rotation.y = rotate_toward(player.turret.rotation.y, aim - player.rotation.y, delta * 2.5)
	if not firing.is_empty():
		shoot(player, 40.0, 1.4, 0.0)
	for e in enemies:
		think(e, delta)
	for s in shells.duplicate():
		var old: Vector3 = s[0].position
		s[0].position += s[1] * delta
		s[4] -= delta
		var hit: bool = s[4] <= 0 or blocked(old, s[0].position)
		for t in (enemies.duplicate() if s[2] else [player]):
			var c := Geometry3D.get_closest_point_to_segment(Vector3(t.position.x, s[0].position.y, t.position.z), old, s[0].position)
			if not hit and Vector2(c.x - t.position.x, c.z - t.position.z).length() < 1.7 * t.scale.x:
				hit = true
				t.hp -= s[3]
				if t != player and t.hp <= 0:
					boom(t.position + Vector3.UP, 2.5)
					enemies.erase(t)
					t.queue_free()
		if hit:
			boom(s[0].position, 0.7)
			s[0].queue_free()
			shells.erase(s)
	var back := Vector3(sin(aim), 0, cos(aim))
	cam.position = cam.position.lerp(player.position + back * 10 + Vector3(0, 6, 0), 1 - exp(-8 * delta))
	cam.look_at(player.position - back * 6 + Vector3(0, 1, 0))
	hud.queue_redraw()
	if player.hp <= 0 or enemies.is_empty():
		finish(player.hp > 0)

func finish(won: bool):
	playing = false
	if won:
		unlocked = max(unlocked, min(level + 1, 10))
		save()
	clear_ui()
	var v := column()
	label(v, tr_(6) if won else tr_(7), 72)
	if won and level < 10:
		button(v, tr_(9), start.bind(level + 1))
	button(v, tr_(10), start.bind(level))
	button(v, tr_(8), menu)
