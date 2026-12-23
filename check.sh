#!/bin/sh
# Creel's own check: its modules compile with nothing from a game but the hooks in examples/plain (and examples/bare: core with no addon), edge scrolling's, Lua's, the invariants', the draw probe's, the delivery market's, the .vox meshes', core's primitives' and the MCP's tests pass
# (and agree with lua5.4, if it's installed: lua_diff.sh).
#   ./check.sh        LOBSTER=<path to the lobster binary> (default: the one the creel command finds, which
#                     creel doctor --fix builds). The creel command's tests need its packages: npm install.
LOBSTER="${LOBSTER:-$(node -e "process.stdout.write(require(process.argv[1]).findLobster().path)" "$(cd "$(dirname "$0")" && pwd)/bin/lobster.js" 2>/dev/null || echo "$HOME/.creel/lobster/bin/lobster")}"
cd "$(dirname "$0")/examples/plain/src" || exit 1
bad=0
for prog in sim_only.lobster all_modules.lobster mcp_server.lobster addon_synth.lobster demo_wire.lobster demo_shapes.lobster demo_input.lobster; do
	out="$("$LOBSTER" --compile-only "$prog" 2>&1 | grep 'error:')"
	if [ -n "$out" ]; then
		echo "$prog:"
		echo "$out"
		bad=1
	else
		echo "$prog: compiles"
	fi
done
# (and Lua for mods, headless: the language, its refusals and its limits)
out="$("$LOBSTER" test_lua.lobster 2>&1)"
echo "$out" | grep -v warning | tail -1
echo "$out" | grep -q "test_lua: .* 0 failed" || bad=1
# (and the per-tick invariants, headless: each one catches a break planted for it)
out="$("$LOBSTER" test_invariants.lobster 2>&1)"
echo "$out" | grep -v warning | tail -1
echo "$out" | grep -q "test_invariants: .* 0 failed" || bad=1
# (and several scenes live in one match, headless: one clock, bodies going between them, a rough one)
out="$("$LOBSTER" test_scenes.lobster 2>&1)"
echo "$out" | grep -v warning | tail -1
echo "$out" | grep -q "test_scenes: .* 0 failed" || bad=1
# (and the draw probe, headless: a site's stage from the sim, the probe's JSON)
out="$("$LOBSTER" test_draw_probe.lobster 2>&1)"
echo "$out" | grep -v warning | tail -1
echo "$out" | grep -q "test_draw_probe: .* 0 failed" || bad=1
# (and a mod sent between machines, headless: its bundle round-trips, a bad one is refused whole; the lobby's mods match)
out="$("$LOBSTER" test_mod_bundle.lobster 2>&1)"
echo "$out" | grep -v warning | tail -1
echo "$out" | grep -q "test_mod_bundle: .* 0 failed" || bad=1
# (and the delivery market, headless: which deliveries go first as the rules say)
out="$("$LOBSTER" test_market.lobster 2>&1)"
echo "$out" | grep -v warning | tail -1
echo "$out" | grep -q "test_market: .* 0 failed" || bad=1
# (and a site's phases, headless: levelled, waiting for goods, going up)
out="$("$LOBSTER" test_site_phase.lobster 2>&1)"
echo "$out" | grep -v warning | tail -1
echo "$out" | grep -q "test_site_phase: .* 0 failed" || bad=1
# (and a .vox model as kit meshes, headless: only the faces that show, standing on the ground, a mesh a palette index)
out="$("$LOBSTER" test_vox_mesh.lobster 2>&1)"
echo "$out" | grep -v warning | tail -1
echo "$out" | grep -q "test_vox_mesh: .* 0 failed" || bad=1
# (and a site's stages as data, headless: each stage's goods asked for once it's reached)
out="$("$LOBSTER" test_build_stages.lobster 2>&1)"
echo "$out" | grep -v warning | tail -1
echo "$out" | grep -q "test_build_stages: .* 0 failed" || bad=1
# (and core's primitives, headless: maths, colliders and queries, bodies, seats, attachment, and the same from Lua)
out="$("$LOBSTER" test_primitives.lobster 2>&1)"
echo "$out" | grep -v warning | tail -1
echo "$out" | grep -q "test_primitives: .* 0 failed" || bad=1
# (and edge scrolling, headless)
out="$("$LOBSTER" test_edge_scroll.lobster 2>&1)"
echo "$out" | grep -v warning | tail -1
echo "$out" | grep -q "test_edge_scroll: .* 0 failed" || bad=1
# (and a pack's own events as rings and floating text, headless: what event_fx makes of each)
out="$("$LOBSTER" test_pack_fx.lobster 2>&1)"
echo "$out" | grep -v warning | tail -1
echo "$out" | grep -q "test_pack_fx: .* 0 failed" || bad=1
# (and the line between core and addons: tools/boundary.js)
if command -v node >/dev/null; then
	out="$(node ../../../tools/boundary.js 2>&1)"
	echo "$out" | tail -1
	echo "$out" | grep -q "; 0 problems" || { echo "$out"; bad=1; }
fi
# (and 3D cameras and wireframe meshes, headless: test_wire.lobster)
out="$("$LOBSTER" test_wire.lobster 2>&1)"
echo "$out" | grep -v warning | tail -1
echo "$out" | grep -q "test_wire: .* 0 failed" || bad=1
# (and input actions, headless: test_actions.lobster)
out="$("$LOBSTER" test_actions.lobster 2>&1)"
echo "$out" | grep -v warning | tail -1
echo "$out" | grep -q "test_actions: .* 0 failed" || bad=1
# (and the creel command: bin/test/test.js)
if command -v node >/dev/null; then
	out="$(LOBSTER="$LOBSTER" node ../../../bin/test/test.js 2>&1)"
	echo "$out" | tail -1
	echo "$out" | grep -q "test_cli: .* 0 failed" || { echo "$out"; bad=1; }
fi
# (and the MCP, driven as an agent would, where there's a Node: mcp/test/test.js)
if command -v node >/dev/null; then
	out="$(LOBSTER="$LOBSTER" node ../../../mcp/test/test.js 2>&1)"
	echo "$out" | grep -v warning | tail -1
	echo "$out" | grep -q "test_mcp: .* 0 failed" || bad=1
fi
# (and core alone, a game with no addon at all: examples/bare compiles, runs, and works over the MCP)
for prog in main.lobster mcp_server.lobster test_bare.lobster; do
	out="$(cd ../../bare/src && "$LOBSTER" --compile-only "$prog" 2>&1 | grep 'error:')"
	if [ -n "$out" ]; then
		echo "bare/$prog:"
		echo "$out"
		bad=1
	fi
done
out="$(cd ../../bare/src && "$LOBSTER" test_bare.lobster 2>&1)"
echo "$out" | grep -v warning | tail -1
echo "$out" | grep -q "test_bare: .* 0 failed" || bad=1
if command -v node >/dev/null; then
	out="$(LOBSTER="$LOBSTER" node ../../../mcp/test/bare.js 2>&1)"
	echo "$out" | tail -1
	echo "$out" | grep -q "test_mcp_bare: .* 0 failed" || { echo "$out"; bad=1; }
fi
# (and the game's real window played with keys, mouse and a pad, where there's Xvfb: mcp/test/window.js)
if command -v node >/dev/null; then
	out="$(LOBSTER="$LOBSTER" node ../../../mcp/test/window.js 2>&1)"
	echo "$out" | tail -1
	echo "$out" | grep -q "test_window: .* 0 failed" || { echo "$out" | grep -v warning | tail -20; bad=1; }
fi
# (and the MCP Apps in a host, where there's Playwright: mcp/test/apps.js)
if command -v node >/dev/null; then
	out="$(LOBSTER="$LOBSTER" node ../../../mcp/test/apps.js 2>&1)"
	echo "$out" | tail -1
	echo "$out" | grep -q "test_apps: \(skipped\|.* 0 failed\)" || { echo "$out"; bad=1; }
fi
# (and against real Lua, where there is one)
if command -v lua5.4 >/dev/null; then
	LOBSTER="$LOBSTER" ../../../lua_diff.sh | tail -1 || bad=1
fi
exit $bad
