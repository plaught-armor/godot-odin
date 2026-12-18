#[compute]
#version 450

// The shader of compute_render_test.gd, through Bag.compute_check (example/src/compute.odin): it
// changes every field of each probe, as compute_probe_shaded there does on the CPU.

layout(local_size_x = 64) in;

#include "compute_probe.glslinc"

layout(set = 0, binding = 0, std430) restrict buffer Probes {
	Gpu_Probe probes[];
};

void main() {
	uint i = gl_GlobalInvocationID.x;
	if (i >= uint(probes.length())) {
		return;
	}
	Gpu_Probe p = probes[i];
	Gpu_Probe q = p;
	q.pos = (p.xform * vec4(p.pos, 1.0)).xyz;
	q.mass = p.mass * 2.0 + float(i);
	q.tint = p.tint.bgra + p.xform[1];
	q.xform[2][1] += 100.0;
	q.flags = p.flags * 3u + uvec4(1u, 2u, 3u, 4u);
	for (int k = 0; k < 2; k++) {
		q.leaves[k].id = p.leaves[k].id ^ 0xffu;
		q.leaves[k].uv = p.leaves[k].uv.yx;
	}
	for (int k = 0; k < 5; k++) {
		q.weights[k] = p.weights[k] + float(k);
	}
	q.hits = -p.hits;
	q.alive = !p.alive;
	probes[i] = q;
}
