/// Helper to open the panel
/datum/lootpanel/proc/open(turf/tile)
	if (tile != source_turf)
		if (source_turf)
			UnregisterSignal(source_turf, list(COMSIG_ATOM_ENTERED, COMSIG_ATOM_AFTER_SUCCESSFUL_INITIALIZED_ON))
		RegisterSignals(tile, list(COMSIG_ATOM_ENTERED, COMSIG_ATOM_AFTER_SUCCESSFUL_INITIALIZED_ON), PROC_REF(on_source_turf_entered))

	source_turf = tile

	populate_contents()
	opening = TRUE
	ui_interact(owner.mob)
	opening = FALSE


/**
 * Called by SSlooting whenever this datum is added to its backlog.
 * Iterates over to_image list to create icons, then removes them.
 * Returns boolean - whether this proc has finished the queue or not.
 */
/datum/lootpanel/proc/process_images()
	// Wait (stay queued) while the UI is still opening, or hasn't loaded yet: tgui drops updates to a UI that isn't
	// initialized, and the panel would keep its icon-less entries. Zombie UIs are closed by tgui after a few seconds.
	var/datum/tgui/opened_ui = SStgui.get_open_ui(owner.mob, src)
	if(opening || (opened_ui && !opened_ui.initialized))
		return FALSE

	for(var/datum/search_object/index as anything in to_image)
		to_image -= index

		if(QDELETED(index) || index.icon)
			continue

		index.generate_icon(owner)

		if(TICK_CHECK)
			break

	var/datum/tgui/window = SStgui.get_open_ui(owner.mob, src)
	if(isnull(window))
		reset_contents()
		return TRUE

	window.send_update()

	return !length(to_image)
