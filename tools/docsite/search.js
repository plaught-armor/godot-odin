// Search over every documented name, from search.txt ("name<TAB>url" lines). Loads the index on
// first use; ranks an exact match of the last name part first, then one that starts with the
// query, then any that contains it.
"use strict";
(() => {
	const root = document.body.dataset.root;
	const input = document.getElementById("search");
	const list = document.getElementById("results");
	const MAX = 40;
	let index = null, loading = null, selected = 0;

	function load() {
		loading ??= fetch(root + "search.txt").then(r => r.text()).then(text => {
			index = text.split("\n").filter(Boolean).map(line => {
				const [name, url] = line.split("\t");
				const lower = name.toLowerCase();
				return { name, url, lower, last: lower.slice(lower.lastIndexOf(".") + 1) };
			});
		});
		return loading;
	}

	function rank(e, q) {
		if (e.last === q || e.lower === q) return 0;
		if (e.last.startsWith(q)) return 1;
		if (e.lower.startsWith(q)) return 2;
		return 3;
	}

	function show() {
		const q = input.value.trim().toLowerCase();
		list.replaceChildren();
		if (!q || !index) return;
		const hits = index.filter(e => e.lower.includes(q));
		hits.sort((a, b) => rank(a, q) - rank(b, q) || a.name.length - b.name.length || (a.name < b.name ? -1 : 1));
		for (const e of hits.slice(0, MAX)) {
			const li = document.createElement("li");
			const a = document.createElement("a");
			a.href = root + e.url;
			a.textContent = e.name;
			li.append(a);
			list.append(li);
		}
		selected = 0;
		mark();
	}

	function mark() {
		list.querySelectorAll("a").forEach((a, i) => a.classList.toggle("on", i === selected));
		list.querySelectorAll("a")[selected]?.scrollIntoView({ block: "nearest" });
	}

	input.addEventListener("focus", load);
	input.addEventListener("input", () => load().then(show));
	input.addEventListener("keydown", ev => {
		const links = list.querySelectorAll("a");
		if (ev.key === "ArrowDown" && links.length) { selected = (selected + 1) % links.length; mark(); ev.preventDefault(); }
		else if (ev.key === "ArrowUp" && links.length) { selected = (selected - 1 + links.length) % links.length; mark(); ev.preventDefault(); }
		else if (ev.key === "Enter" && links[selected]) { location.href = links[selected].href; }
		else if (ev.key === "Escape") { input.value = ""; list.replaceChildren(); input.blur(); }
	});
	document.addEventListener("keydown", ev => {
		if (ev.key === "/" && document.activeElement !== input) { ev.preventDefault(); input.focus(); }
	});
	document.addEventListener("click", ev => {
		if (!ev.target.closest(".search")) list.replaceChildren();
	});
})();
