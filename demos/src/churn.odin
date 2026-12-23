package demos

import "../../godot"
import "core:math"

// Short-lived projectiles from one emitter: each step spawns a batch and despawns the ones whose
// lifetime ran out, so the handle pool churns. Position, velocity and lifetime are dense columns
// of the pool's rows; a removal moves the last row into the freed one in every column. A zone
// sweeps across the field and tags each projectile it touches by putting its handle in a set, in
// place of a bool column; the draw tints the set's members. Everything is drawn through one
// Multimesh_Batch. `project/churn/churn_sim.gd` does the same in GDScript.
Churn :: struct {
	pool:      godot.Handle_Pool `godot:"-"`,
	tagged:    godot.Handle_Set `godot:"-"`,
	px, py:    []f64 `godot:"-"`,
	vx, vy:    []f64 `godot:"-"`,
	life:      []f64 `godot:"-"`,
	batch:     godot.Multimesh_Batch `godot:"-"`,
	width:     f64 `godot:"-"`,
	height:    f64 `godot:"-"`,
	zone_x:    f64 `godot:"-"`,
	zone_dir:  f64 `godot:"-"`,
	rng:       u32 `godot:"-"`,
	despawned: int `godot:"-"`,
}

// Projectile speed along each axis, at most (px/s).
CHURN_SPEED :: 300.0
// Lifetime: at least CHURN_LIFE, plus up to CHURN_LIFE_SPREAD more (s).
CHURN_LIFE :: 0.5
CHURN_LIFE_SPREAD :: 1.5
// The tagging zone: its radius (px), its sweep speed (px/s), and its height as a share of the
// field's.
CHURN_ZONE_RADIUS :: 90.0
CHURN_ZONE_SPEED :: 240.0
CHURN_ZONE_HEIGHT :: 0.3
// The instance colors, plain and tagged: dyadic, so both backends write the same floats.
CHURN_PLAIN :: godot.Color{1, 0.875, 0.5, 1}
CHURN_TAGGED :: godot.Color{1, 0.25, 0.375, 1}

register_churn :: proc() {
	c := godot.class(Churn, "ChurnOdin", "RefCounted", churn_notification)
	godot.method(c, "setup", churn_setup, {"capacity", "width", "height", "seed", "multimesh"})
	godot.method(c, "clear", churn_free)
	godot.method(c, "step", churn_step, {"delta", "spawns"})
	godot.method(c, "live", churn_live)
	godot.method(c, "tagged", churn_tagged)
	godot.method(c, "despawned", churn_despawned)
}

churn_notification :: proc(self: ^Churn, what: i64) {
	if what == godot.Object_NOTIFICATION_PREDELETE { churn_free(self) }
}

// Drops every projectile and frees the columns. The multimesh keeps what it was last sent.
churn_free :: proc(self: ^Churn) {
	godot.handle_pool_destroy(&self.pool)
	godot.handle_set_destroy(&self.tagged)
	delete(self.px); delete(self.py); delete(self.vx); delete(self.vy); delete(self.life)
	godot.multimesh_batch_destroy(&self.batch)
	self.px, self.py, self.vx, self.vy, self.life = nil, nil, nil, nil, nil
	self.despawned = 0
}

// Room for `capacity` projectiles over a `width` by `height` field (px), drawn into `multimesh`,
// a 2D multimesh that holds `capacity` instances with colors. `seed` must not be 0.
churn_setup :: proc(self: ^Churn, capacity: i64, width, height: f64, seed: i64, multimesh: godot.RID) {
	assert(capacity > 0 && seed != 0 && width > 2 * CHURN_ZONE_RADIUS)
	churn_free(self)
	n := int(capacity)
	self.pool = godot.handle_pool_make(n)
	self.tagged = godot.handle_set_make(n)
	self.px = make([]f64, n); self.py = make([]f64, n)
	self.vx = make([]f64, n); self.vy = make([]f64, n)
	self.life = make([]f64, n)
	self.batch = godot.multimesh_batch_make(multimesh, n, is_2d = true, colors = true, allocate = false)
	self.width, self.height = width, height
	self.zone_x, self.zone_dir = CHURN_ZONE_RADIUS, 1
	self.rng = u32(seed)
}

// Advances `delta` seconds: moves and ages every projectile, despawns the expired ones, spawns
// `spawns` more while the pool has room, tags the ones in the zone, and draws them.
churn_step :: proc(self: ^Churn, delta: f64, spawns: i64) {
	churn_move(self, delta)
	churn_expire(self)
	churn_spawn(self, int(spawns))
	churn_zone(self, delta)
	churn_write(self)
	godot.multimesh_batch_send(&self.batch, visible = self.pool.count)
}

churn_live :: proc(self: ^Churn) -> i64 { return i64(self.pool.count) }
churn_tagged :: proc(self: ^Churn) -> i64 { return i64(self.tagged.count) }
churn_despawned :: proc(self: ^Churn) -> i64 { return i64(self.despawned) }

@(private = "file")
churn_move :: proc(self: ^Churn, delta: f64) #no_bounds_check {
	for i in 0 ..< self.pool.count {
		self.px[i] += self.vx[i] * delta
		self.py[i] += self.vy[i] * delta
		self.life[i] -= delta
	}
}

// Removes every projectile out of lifetime, moving the last row into its place in each column.
// A moved-in row is checked in its turn, so the pass stays one pass.
@(private = "file")
churn_expire :: proc(self: ^Churn) {
	i := 0
	// Each pass keeps a row and moves on, or removes one and shrinks the pool: `count` passes.
	passes := self.pool.count
	for _ in 0 ..< passes {
		if i >= self.pool.count { break }
		if self.life[i] > 0 {
			i += 1
			continue
		}
		h := godot.handle_pool_handle(&self.pool, i)
		godot.handle_set_remove(&self.tagged, h)
		to, from, _ := godot.handle_pool_remove(&self.pool, h)
		godot.column_move(self.px, to, from)
		godot.column_move(self.py, to, from)
		godot.column_move(self.vx, to, from)
		godot.column_move(self.vy, to, from)
		godot.column_move(self.life, to, from)
		self.despawned += 1
	}
}

// Spawns up to `k` projectiles at the field's centre; a full pool stops the batch.
@(private = "file")
churn_spawn :: proc(self: ^Churn, k: int) {
	for _ in 0 ..< k {
		_, row, ok := godot.handle_pool_add(&self.pool)
		if !ok { break }
		self.px[row] = self.width * 0.5
		self.py[row] = self.height * 0.5
		self.vx[row] = (random_unit(&self.rng) * 2 - 1) * CHURN_SPEED
		self.vy[row] = (random_unit(&self.rng) * 2 - 1) * CHURN_SPEED
		self.life[row] = CHURN_LIFE + random_unit(&self.rng) * CHURN_LIFE_SPREAD
	}
}

// Sweeps the zone along its line, bouncing at the field's edges, and tags every projectile in it.
@(private = "file")
churn_zone :: proc(self: ^Churn, delta: f64) #no_bounds_check {
	self.zone_x += self.zone_dir * CHURN_ZONE_SPEED * delta
	if self.zone_x > self.width - CHURN_ZONE_RADIUS {
		self.zone_x = self.width - CHURN_ZONE_RADIUS
		self.zone_dir = -1
	} else if self.zone_x < CHURN_ZONE_RADIUS {
		self.zone_x = CHURN_ZONE_RADIUS
		self.zone_dir = 1
	}
	zy := self.height * CHURN_ZONE_HEIGHT
	r2 := CHURN_ZONE_RADIUS * CHURN_ZONE_RADIUS
	for i in 0 ..< self.pool.count {
		dx := self.px[i] - self.zone_x
		dy := self.py[i] - zy
		if dx * dx + dy * dy < r2 { godot.handle_set_insert(&self.tagged, godot.handle_pool_handle(&self.pool, i)) }
	}
}

// One instance per projectile, facing along its velocity in the plain color; then the tagged
// set's members, and only they, tinted.
@(private = "file")
churn_write :: proc(self: ^Churn) #no_bounds_check {
	for i in 0 ..< self.pool.count {
		ux, uy := 1.0, 0.0
		s := math.sqrt(self.vx[i] * self.vx[i] + self.vy[i] * self.vy[i])
		if s > 0 {
			ux = self.vx[i] / s
			uy = self.vy[i] / s
		}
		t := godot.Transform2D{x = {f32(ux), f32(uy)}, y = {f32(-uy), f32(ux)}, origin = {f32(self.px[i]), f32(self.py[i])}}
		godot.multimesh_put_transform_2d(&self.batch, i, t)
		godot.multimesh_put_color(&self.batch, i, CHURN_PLAIN)
	}
	for h in godot.handle_set_items(&self.tagged) {
		row, _ := godot.handle_pool_dense(&self.pool, h)
		godot.multimesh_put_color(&self.batch, row, CHURN_TAGGED)
	}
}
