#[compute]
#version 450

// One step of the compute particles demo, for both ComputeParticlesOdin (demos/src/compute.odin)
// and ComputeParticlesGd (compute_particles_gd.gd): gravity, a bounce off the floor at half speed,
// and a respawn from an integer hash when a particle's life runs out. particle_hash, particle_unit
// and particle_spawn match the procs of the same names in compute.odin.

layout(local_size_x = 64) in;

#include "particles.glslinc"

layout(set = 0, binding = 0, std430) restrict buffer Particles {
	Particle particles[];
};

layout(push_constant, std430) uniform Push {
	float dt;
	float gravity;
	float floor_y;
	uint frame;
} push;

uint particle_hash(uint x) {
	x ^= x >> 16;
	x *= 0x7feb352du;
	x ^= x >> 15;
	x *= 0x846ca68bu;
	x ^= x >> 16;
	return x;
}

float particle_unit(uint h) {
	return float(h >> 8) * (1.0 / 16777216.0);
}

Particle particle_spawn(uint h) {
	Particle p;
	p.pos = vec3(particle_unit(particle_hash(h)) * 2.0 - 1.0, 4.0, particle_unit(particle_hash(h + 1u)) * 2.0 - 1.0);
	p.vel = vec3(particle_unit(particle_hash(h + 2u)) * 2.0 - 1.0, particle_unit(particle_hash(h + 3u)) * 3.0, particle_unit(particle_hash(h + 4u)) * 2.0 - 1.0);
	p.life = 1.0 + particle_unit(particle_hash(h + 5u)) * 2.0;
	p.seed = h;
	return p;
}

void main() {
	uint i = gl_GlobalInvocationID.x;
	if (i >= uint(particles.length())) {
		return;
	}
	Particle p = particles[i];
	p.vel.y -= push.gravity * push.dt;
	p.pos += p.vel * push.dt;
	if (p.pos.y < push.floor_y) {
		p.pos.y = push.floor_y + (push.floor_y - p.pos.y) * 0.5;
		p.vel.y = -p.vel.y * 0.5;
	}
	p.life -= push.dt;
	if (p.life <= 0.0) {
		p = particle_spawn(particle_hash(p.seed ^ (push.frame * 0x9e3779b9u)));
	}
	particles[i] = p;
}
