/// Checks that the native navmap pathfinder finds the same paths as the DM fallback.
/// The two break ties between equally good routes differently (the native frontier is FIFO among equal
/// estimates, the DM heap isn't), so routes only have to be equally good: same length and the same number
/// of diagonal steps (which cost more), with the same endpoints.
/// Skipped when the native library isn't available.
/datum/unit_test/navmap_native_matches_dm
	priority = TEST_LONGER

/datum/unit_test/navmap_native_matches_dm/Run()
	if(!navmap_pathfinder_available())
		TEST_NOTICE(src, "Native navmap pathfinder unavailable, skipping: [GLOB.navmap_pathfinder_error]")
		return

	var/list/station_levels = SSmapping.levels_by_trait(ZTRAIT_STATION)
	TEST_ASSERT(length(station_levels), "No station z-level")
	var/z = station_levels[1]

	var/list/turf/open/floor/floors = list()
	for(var/turf/open/floor/floor in Z_TURFS(z))
		if(floor.density || !istype(get_area(floor), /area/station))
			continue
		floors += floor
	TEST_ASSERT(length(floors) >= 2, "Not enough station floors to path between")

	// The DM fallback stops if the requester is gone
	var/obj/item/pen/requester = allocate(/obj/item/pen)
	var/list/profiles = list("baseline", "flying", "all-access")
	// A fixed, spread out sample of start and end points
	var/pairs = min(60, length(floors))
	var/compared = 0
	var/found = 0
	var/identical = 0
	for(var/i in 1 to pairs)
		var/turf/start = floors[((i * 7919) % length(floors)) + 1]
		var/turf/end = floors[((i * 104729 + 13) % length(floors)) + 1]
		if(start == end)
			continue
		for(var/profile in profiles)
			var/datum/can_pass_info/pass_info = nav_debug_profile(profile, null)
			var/list/native_actions = list()
			var/list/dm_actions = list()
			var/list/native_path = navmap_pathfinder_blocking(requester, start, end, pass_info, 250, 0, TRUE, null, DIAGONAL_DO_NOTHING, FALSE, use_dm_implementation = FALSE, allow_tick_yield = FALSE, action_sidecar = native_actions)
			var/list/dm_path = navmap_pathfinder_blocking(requester, start, end, pass_info, 250, 0, TRUE, null, DIAGONAL_DO_NOTHING, FALSE, use_dm_implementation = TRUE, allow_tick_yield = FALSE, action_sidecar = dm_actions)
			compared++
			if(length(dm_path))
				found++

			// The incremental native search (start/resume), as movement loops use it, finds the same route
			var/list/async_path = navmap_native_async_search(requester, start, end, pass_info)
			if(!navmap_lists_equal(native_path, async_path))
				TEST_FAIL("[profile] path from [AREACOORD(start)] to [AREACOORD(end)]: the incremental native search found [length(async_path)] turfs, the blocking one [length(native_path)]")

			var/description = "[profile] path from [AREACOORD(start)] to [AREACOORD(end)]"
			if(length(native_path) != length(dm_path))
				TEST_FAIL("[description]: native found [length(native_path)] turfs, the DM fallback [length(dm_path)]")
				continue
			if(!length(dm_path))
				continue
			// Both report "no action" per step, as null (native) or 0 (DM)
			for(var/j in 1 to length(native_actions))
				native_actions[j] ||= 0
			if(navmap_lists_equal(native_path, dm_path))
				identical++
				if(!navmap_lists_equal(native_actions, dm_actions))
					TEST_FAIL("[description]: actions differ, native [json_encode(native_actions)], DM [json_encode(dm_actions)]")
				continue

			var/native_error = navmap_check_route(native_path, start, end)
			var/dm_error = navmap_check_route(dm_path, start, end)
			if(native_error || dm_error)
				TEST_FAIL("[description]: invalid route. Native: [native_error || "ok"]; DM: [dm_error || "ok"]")
			else if(navmap_count_diagonals(native_path, start) != navmap_count_diagonals(dm_path, start))
				TEST_FAIL("[description]: native route has [navmap_count_diagonals(native_path, start)] diagonal steps, the DM fallback's [navmap_count_diagonals(dm_path, start)]")

	TEST_NOTICE(src, "Compared [compared] native and DM fallback searches: [found] found a path, [identical] of those identical")

/datum/unit_test/navmap_native_matches_dm/proc/navmap_native_async_search(atom/movable/requester, turf/start, turf/end, datum/can_pass_info/pass_info)
	var/datum/pathfind/navmap/search = new()
	search.start = start
	search.allow_tick_yield = FALSE
	search.setup_with_pass_info(requester, end, 250, 0, pass_info, TRUE, null, FALSE, DIAGONAL_DO_NOTHING, null, FALSE, 0, FALSE, null)
	if(!search.start())
		qdel(search)
		return list()
	while(!search.complete)
		if(!search.search_step())
			search.early_exit()
			return list()
	var/list/result = search.path ? search.path.Copy() : list()
	qdel(search)
	return result

/datum/unit_test/navmap_native_matches_dm/proc/navmap_lists_equal(list/first, list/second)
	if(length(first) != length(second))
		return FALSE
	for(var/i in 1 to length(first))
		if(first[i] != second[i])
			return FALSE
	return TRUE

/// Returns why a route isn't a chain of adjacent turfs from start to end, or null if it is
/datum/unit_test/navmap_native_matches_dm/proc/navmap_check_route(list/turf/route, turf/start, turf/end)
	if(route[length(route)] != end)
		return "ends at [COORD(route[length(route)])]"
	var/turf/previous = start
	for(var/turf/step as anything in route)
		if(step != start && get_dist(previous, step) != 1)
			return "jumps from [COORD(previous)] to [COORD(step)]"
		previous = step
	return null

/datum/unit_test/navmap_native_matches_dm/proc/navmap_count_diagonals(list/turf/route, turf/start)
	var/count = 0
	var/turf/previous = start
	for(var/turf/step as anything in route)
		if(previous.x != step.x && previous.y != step.y)
			count++
		previous = step
	return count
