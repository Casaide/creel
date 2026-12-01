// ------------------------------------------------------------------ the visibility addon (#264)
// Fog of war's sim side: what each team sees and has seen (lib/fog). A game takes it with
//   import from "<creel>/addons/visibility"
//   import lib.fog          (with the sim's modules, before what reads it)
//   import visibility       (after lib.world: this installs it)
// It puts its system after "match" and its first look at the match's start (core/schedule).

addon_install("visibility"):
    schedule_after("match", "fog", "visibility"): fog_tick()
    start_add("fog", "visibility"):
        for(fog_teams()) team: fog_update_team(team)
