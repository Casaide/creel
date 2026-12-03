// ------------------------------------------------------------------ the fog addon's sim (#264, #293)
// Fog of war's sim side: what each team sees and has seen (lib/fog). A game takes it with
//   creel add fog           (its folder on Lobster's import path)
//   import lib.fog          (with the sim's modules, before what reads it)
//   import visibility       (after lib.world: this installs it)
// It puts its system after "match" and its first look at the match's start (core/schedule). It draws nothing: how
// the fog looks is game/fog_look, a module of its own that a headless program never imports.

addon_install("fog"):
    schedule_after("match", "fog", "fog"): fog_tick()
    start_add("fog", "fog"):
        for(fog_teams()) team: fog_update_team(team)
